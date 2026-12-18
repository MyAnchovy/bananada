import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/data/services/location_service.dart';
import 'package:bananada/data/services/photo_upload_service.dart';
import 'package:bananada/data/services/telegram_notify_service.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/theme/app_typography.dart';
import 'package:bananada/ui/core/widgets/auth_email_otp_sheet.dart';
import 'package:bananada/ui/core/widgets/photo_picker_strip.dart';
import 'package:bananada/ui/features/auth/view_models/auth_view_model.dart';
import 'package:bananada/ui/features/cache_create/view_models/create_cache_view_model.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

/// 3-step wizard (`/create-cache`) for creating a Tea Cache («Чайный тайник»)
/// with 4 offline-safe formats, secret moderator container photo, and mandatory
/// legal/safety checklist.
class CreateCacheScreen extends StatefulWidget {
  const CreateCacheScreen({
    required this.mapViewModel,
    required this.authViewModel,
    required this.pointRepository,
    required this.photoUploadService,
    required this.locationService,
    required this.telegramNotifyService,
    this.initialCenter,
    this.tileProvider,
    super.key,
  });

  final MapViewModel mapViewModel;
  final AuthViewModel authViewModel;
  final PointRepository pointRepository;
  final PhotoUploadService photoUploadService;
  final LocationService locationService;
  final TelegramNotifyService telegramNotifyService;
  final LatLng? initialCenter;
  final TileProvider? tileProvider;

  @override
  State<CreateCacheScreen> createState() => _CreateCacheScreenState();
}

class _CreateCacheScreenState extends State<CreateCacheScreen> {
  late final CreateCacheViewModel _viewModel;
  final MapController _mapController = MapController();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _contentsController = TextEditingController();
  final TextEditingController _hintController = TextEditingController();
  final TextEditingController _venueNameController = TextEditingController();
  final TextEditingController _venueAddressController = TextEditingController();
  final TextEditingController _venueHoursController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final center = widget.initialCenter ??
        widget.mapViewModel.userLocation ??
        MapViewModel.defaultCenter;
    _viewModel = CreateCacheViewModel(
      pointRepository: widget.pointRepository,
      photoUploadService: widget.photoUploadService,
      locationService: widget.locationService,
      telegramNotifyService: widget.telegramNotifyService,
      initialCoordinates: center,
    );
  }

  @override
  void dispose() {
    _viewModel.dispose();
    _mapController.dispose();
    _titleController.dispose();
    _descriptionController.dispose();
    _contentsController.dispose();
    _hintController.dispose();
    _venueNameController.dispose();
    _venueAddressController.dispose();
    _venueHoursController.dispose();
    super.dispose();
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _handleSnapGps() async {
    final res = await _viewModel.snapToUserGps();
    if (!mounted) return;
    if (res.isSuccess && res.coordinates != null) {
      _mapController.move(res.coordinates!, 16.0);
    } else if (res.errorMessage != null) {
      _showSnack(res.errorMessage!);
    }
  }

  Future<void> _pickSecretPhoto() async {
    final authed = await AuthEmailOtpSheet.ensureAuthenticated(
      context,
      authViewModel: widget.authViewModel,
      reasonText: 'Войдите, чтобы загрузить фото контейнера для проверки.',
    );
    if (!authed || !mounted) return;

    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            AppSpacing.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.borderStrong,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Semantics(
                header: true,
                child: Text(
                  'Фото контейнера для модератора',
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Этот снимок хранится в закрытом разделе и виден только модератору при проверке тайника.',
                style: Theme.of(sheetContext).textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton.icon(
                onPressed: () =>
                    Navigator.of(sheetContext).pop(ImageSource.camera),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.cachePrimary,
                ),
                icon: const Icon(Icons.photo_camera_rounded, size: 20),
                label: const Text('Снять контейнер на камеру'),
              ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                onPressed: () =>
                    Navigator.of(sheetContext).pop(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined, size: 20),
                label: const Text('Выбрать из галереи'),
              ),
            ],
          ),
        ),
      ),
    );

    if (source == null || !mounted) return;
    final err = await _viewModel.pickSecretPhoto(
      source: source,
      accessToken: widget.authViewModel.accessToken,
    );
    if (err != null) {
      _showSnack(err);
    } else if (_viewModel.secretModeratorPhoto != null) {
      _showSnack('Фото контейнера загружено для модератора.');
    }
  }

  Future<void> _pickLandmarkPhotos(ImageSource source) async {
    final authed = await AuthEmailOtpSheet.ensureAuthenticated(
      context,
      authViewModel: widget.authViewModel,
      reasonText: 'Войдите, чтобы прикрепить фото-ориентиры.',
    );
    if (!authed || !mounted) return;

    final err = await _viewModel.pickLandmarkPhotos(
      source: source,
      accessToken: widget.authViewModel.accessToken,
    );
    if (err != null) {
      _showSnack(err);
    }
  }

  void _handleNextStep() {
    if (_viewModel.currentStep == 0) {
      _viewModel.setStep(1);
      return;
    }
    if (_viewModel.currentStep == 1) {
      final err = _viewModel.validateDetailsStep();
      if (err != null) {
        _showSnack(err);
        return;
      }
      _viewModel.setStep(2);
    }
  }

  Future<void> _handleSubmit() async {
    final authed = await AuthEmailOtpSheet.ensureAuthenticated(
      context,
      authViewModel: widget.authViewModel,
      reasonText: 'Войдите, чтобы отправить чайный тайник на модерацию.',
    );
    if (!authed || !mounted) return;

    final result = await _viewModel.submit(
      accessToken: widget.authViewModel.accessToken,
    );
    if (!mounted) return;
    if (result == null) {
      // Step 3 already displays `_viewModel.errorMessage` in a live-region
      // alert card, so only emit a SnackBar if we aren't on step 2.
      if (_viewModel.errorMessage != null && _viewModel.currentStep != 2) {
        _showSnack(_viewModel.errorMessage!);
      }
      return;
    }

    final createdPoint = MapPoint(
      id: result.pointId,
      category: PointCategory.cache,
      title: _viewModel.title.trim(),
      lat: result.displayLat,
      lng: result.displayLng,
      updatedAt: DateTime.now().toUtc(),
      cacheStatus: result.cacheStatus,
      cacheMode: _viewModel.cacheMode,
      cacheFormat: _viewModel.cacheFormat,
      cacheRadiusMeters: result.radiusMeters,
      cacheContentsSummary:
          _viewModel.isSurprise ? null : _viewModel.publicContentDesc.trim(),
      cacheHint: _viewModel.hintText.trim().isEmpty
          ? null
          : _viewModel.hintText.trim(),
      coverThumbPath: _viewModel.landmarkPhotos.isNotEmpty
          ? _viewModel.landmarkPhotos.first.thumbPath
          : null,
      description: _viewModel.description.trim().isEmpty
          ? null
          : _viewModel.description.trim(),
    );

    _showSnack(
      'Тайник отправлен на модерацию! Когда его одобрят, он появится на карте.',
    );
    context.pushReplacement('/point/${result.pointId}', extra: createdPoint);
  }

  @override
  Widget build(BuildContext context) {
    final trust = widget.authViewModel.profile?.trustLevel;
    final canCreateCache = trust == TrustLevel.trusted ||
        trust == TrustLevel.keeper ||
        trust == TrustLevel.admin;

    if (!canCreateCache) {
      return Scaffold(
        appBar: AppBar(title: const Text('Чайный тайник')),
        body: Center(
          child: SingleChildScrollView(
            padding: AppSpacing.dialogPadding,
            child: Card(
              child: Padding(
                padding: AppSpacing.cardPadding,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const Icon(
                      Icons.inventory_2_outlined,
                      size: 44,
                      color: AppColors.cachePrimary,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Semantics(
                      header: true,
                      child: Text(
                        'Доступно проверенным участникам',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Для безопасности сообщества оставлять новые чайные '
                      'тайники могут участники уровня «Проверенный» и выше '
                      '(нужно 2 подтверждения ваших точек или приглашение Хранителя). '
                      'Находить и отмечать существующие тайники можно уже сейчас!',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    FilledButton(
                      onPressed: () => context.pop(),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.cachePrimary,
                      ),
                      child: const Text('Понятно'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, _) {
        final step = _viewModel.currentStep;
        final stepTitles = const <String>[
          'Новый тайник (1/3)',
          'Содержимое и фото (2/3)',
          'Проверка безопасности (3/3)',
        ];

        return Scaffold(
          appBar: AppBar(
            title: Text(stepTitles[step]),
            leading: IconButton(
              onPressed: () {
                if (step > 0) {
                  _viewModel.setStep(step - 1);
                } else {
                  context.pop();
                }
              },
              tooltip: step == 0 ? 'Закрыть' : 'Предыдущий шаг',
              icon: Icon(
                step == 0 ? Icons.close_rounded : Icons.arrow_back_rounded,
              ),
            ),
          ),
          body: Column(
            children: <Widget>[
              LinearProgressIndicator(
                value: (step + 1) / 3,
                minHeight: AppSpacing.xxs,
                semanticsLabel: 'Шаг ${step + 1} из 3',
                backgroundColor: AppColors.borderSubtle,
                color: AppColors.cachePrimary,
              ),
              Expanded(
                child: switch (step) {
                  0 => _buildStepLocationAndFormat(context),
                  1 => _buildStepDetailsAndPhotos(context),
                  _ => _buildStepSafetyChecklist(context),
                },
              ),
            ],
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                color: AppColors.surfacePrimary,
                border: Border(
                  top: BorderSide(color: AppColors.borderSubtle),
                ),
              ),
              child: Padding(
                padding: AppSpacing.sheetFooterPadding,
                child: step == 0
                    ? FilledButton.icon(
                        onPressed: _handleNextStep,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.cachePrimary,
                        ),
                        icon: const Icon(Icons.arrow_forward_rounded, size: 20),
                        label: const Text('Далее: содержимое и фото'),
                      )
                    : Row(
                        children: <Widget>[
                          OutlinedButton(
                            onPressed: _viewModel.isSubmitting
                                ? null
                                : () => _viewModel.setStep(step - 1),
                            child: const Text('Назад'),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: step == 1
                                ? FilledButton.icon(
                                    onPressed: _viewModel.isAnyUploadActive
                                        ? null
                                        : _handleNextStep,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: AppColors.cachePrimary,
                                    ),
                                    icon: const Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 20,
                                    ),
                                    label: const Text('Далее: правила'),
                                  )
                                : FilledButton.icon(
                                    onPressed: (_viewModel.isSubmitting ||
                                            !_viewModel.allSafetyChecksPassed)
                                        ? null
                                        : _handleSubmit,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: AppColors.cachePrimary,
                                    ),
                                    icon: _viewModel.isSubmitting
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: ExcludeSemantics(
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                          )
                                        : const Icon(
                                            Icons.send_rounded,
                                            size: 20,
                                          ),
                                    label: Text(
                                      _viewModel.isSubmitting
                                          ? 'Отправка...'
                                          : 'Отправить на модерацию',
                                    ),
                                  ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildStepLocationAndFormat(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final coords = _viewModel.coordinates;

    return ListView(
      padding: AppSpacing.screenListPadding,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text('1. Точное место тайника', style: textTheme.titleMedium),
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          _viewModel.isRadiusFormat
              ? 'Укажите точную точку. На карте для игроков сервер автоматически сместит центр круга, чтобы тайник был внутри зоны поиска.'
              : 'Двигайте карту, чтобы навести ромб точно на место контейнера или чайной полки.',
          style: textTheme.bodySmall,
        ),
        const SizedBox(height: AppSpacing.sm),

        ClipRRect(
          borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.borderSubtle),
              borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
            ),
            child: SizedBox(
              height: 224,
              child: Stack(
                children: <Widget>[
                  Semantics(
                    label: 'Карта выбора места чайного тайника',
                    child: FlutterMap(
                      mapController: _mapController,
                      options: MapOptions(
                        initialCenter: coords,
                        initialZoom: 15.2,
                        minZoom: 4,
                        maxZoom: 18,
                        backgroundColor: AppColors.mapCanvasBg,
                        onPositionChanged: (camera, hasGesture) {
                          if (hasGesture) {
                            _viewModel.setCoordinates(camera.center);
                          }
                        },
                      ),
                      children: <Widget>[
                        TileLayer(
                          urlTemplate: widget.mapViewModel.safeTileUrl,
                          userAgentPackageName: AppLinks.packageName,
                          tileProvider: widget.tileProvider,
                        ),
                        if (_viewModel.isRadiusFormat)
                          CircleLayer(
                            circles: <CircleMarker>[
                              CircleMarker(
                                point: coords,
                                radius: _viewModel.radiusMeters.toDouble(),
                                useRadiusInMeter: true,
                                color: AppColors.cachePrimary
                                    .withValues(alpha: 0.14),
                                borderColor: AppColors.cachePrimary,
                                borderStrokeWidth: 2,
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  ExcludeSemantics(
                    child: IgnorePointer(
                      child: Center(
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: AppColors.cachePrimary,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppColors.surfacePrimary,
                              width: 3,
                            ),
                          ),
                          child: const Icon(
                            Icons.inventory_2_rounded,
                            color: AppColors.surfacePrimary,
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: AppSpacing.sm,
                    right: AppSpacing.sm,
                    bottom: AppSpacing.sm,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Expanded(
                          child: Align(
                            alignment: Alignment.bottomLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.sm,
                                vertical: AppSpacing.xxs,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.surfacePrimary
                                    .withValues(alpha: 0.94),
                                borderRadius:
                                    BorderRadius.circular(AppSpacing.radiusSm),
                                border:
                                    Border.all(color: AppColors.borderSubtle),
                              ),
                              child: Text(
                                '${coords.latitude.toStringAsFixed(5)}, '
                                '${coords.longitude.toStringAsFixed(5)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.tabularLabel(
                                  fontSize: 12,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Semantics(
                          container: true,
                          button: true,
                          enabled: !_viewModel.isLocating,
                          label: _viewModel.isLocating
                              ? 'Определяем GPS'
                              : 'Навести на моё местоположение GPS',
                          child: Material(
                            color: AppColors.surfacePrimary,
                            elevation: 3,
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(AppSpacing.radiusMd),
                              side:
                                  const BorderSide(color: AppColors.borderSubtle),
                            ),
                            child: InkWell(
                              onTap: _viewModel.isLocating
                                  ? null
                                  : _handleSnapGps,
                              borderRadius:
                                  BorderRadius.circular(AppSpacing.radiusMd),
                              child: ExcludeSemantics(
                                child: SizedBox(
                                  width: 48,
                                  height: 48,
                                  child: _viewModel.isLocating
                                      ? const Center(
                                          child: SizedBox(
                                            width: 20,
                                            height: 20,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: AppColors.cachePrimary,
                                            ),
                                          ),
                                        )
                                      : const Icon(
                                          Icons.my_location_rounded,
                                          color: AppColors.cachePrimary,
                                        ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        Semantics(
          header: true,
          child: Text('2. Формат поиска (офлайн-дружелюбный)',
              style: textTheme.titleMedium),
        ),
        const SizedBox(height: AppSpacing.xs),
        for (final format in CacheFormat.values) ...<Widget>[
          _FormatRadioCard(
            title: format.label,
            subtitle: _formatDescription(format),
            isSelected: _viewModel.cacheFormat == format,
            onTap: () => _viewModel.setCacheFormat(format),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],

        if (_viewModel.isRadiusFormat) ...<Widget>[
          const SizedBox(height: AppSpacing.sm),
          Semantics(
            header: true,
            child: Text(
              'Радиус зоны поиска (${_viewModel.radiusMeters} м)',
              style: textTheme.titleSmall,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: <Widget>[
              for (final meters in CreateCacheViewModel.radiusPresets)
                ChoiceChip(
                  label: Text('$meters м'),
                  selected: _viewModel.radiusMeters == meters,
                  onSelected: (_) => _viewModel.setRadiusMeters(meters),
                ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.md),

        Semantics(
          header: true,
          child: Text('3. Режим тайника', style: textTheme.titleMedium),
        ),
        const SizedBox(height: AppSpacing.xs),
        for (final mode in CacheMode.values) ...<Widget>[
          _FormatRadioCard(
            title: mode.label,
            subtitle: mode == CacheMode.exchange
                ? 'Игрок берёт чай и оставляет свой взамен, сундучок живёт долго.'
                : 'Первый нашедший забирает подарок, после чего тайник уходит в архив.',
            isSelected: _viewModel.cacheMode == mode,
            onTap: () => _viewModel.setCacheMode(mode),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        const SizedBox(height: AppSpacing.xl),
      ],
    );
  }

  Widget _buildStepDetailsAndPhotos(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      padding: AppSpacing.screenListPadding,
      children: <Widget>[
        TextField(
          controller: _titleController,
          onChanged: _viewModel.setTitle,
          maxLength: 120,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: 'Название тайника (обязательно)',
            hintText: 'Например: Чайный сундучок у старой сосны',
            filled: true,
            fillColor: AppColors.surfacePrimary,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),

        // Surprise toggle card
        Card(
          child: SwitchListTile(
            value: _viewModel.isSurprise,
            onChanged: _viewModel.setSurprise,
            activeThumbColor: AppColors.surfacePrimary,
            activeTrackColor: AppColors.cachePrimary,
            title: Text(
              'Оставить содержимое сюрпризом',
              style: textTheme.titleSmall,
            ),
            subtitle: Text(
              'Игроки не увидят описание чая до находки, но модератору нужно фото контейнера.',
              style: textTheme.bodySmall,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),

        if (!_viewModel.isSurprise) ...<Widget>[
          TextField(
            controller: _contentsController,
            onChanged: _viewModel.setPublicContentDesc,
            maxLines: 2,
            maxLength: 500,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Что лежит внутри (обязательно)',
              hintText: 'Например: 30 г шу пуэра 2019 и пиала в плотном боксе',
              filled: true,
              fillColor: AppColors.surfacePrimary,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],

        // Private moderator container photo card
        Card(
          color: AppColors.cacheSoft.withValues(alpha: 0.55),
          child: Padding(
            padding: AppSpacing.cardPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(
                      Icons.verified_user_outlined,
                      size: 20,
                      color: AppColors.cacheDark,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          _viewModel.isSurprise
                              ? 'Фото контейнера для модератора (обязательно)'
                              : 'Фото контейнера для модератора (рекомендуем)',
                          style: textTheme.titleSmall?.copyWith(
                            color: AppColors.cacheDark,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  'Снимок жёсткого контейнера и содержимого уходит в закрытое хранилище только для модератора. На карте его никто не увидит.',
                  style: textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                if (_viewModel.secretModeratorPhoto != null)
                  Row(
                    children: <Widget>[
                      if (_viewModel.secretModeratorPhoto!.localPreviewBytes !=
                          null)
                        ClipRRect(
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusSm),
                          child: Image.memory(
                            _viewModel.secretModeratorPhoto!.localPreviewBytes!,
                            width: 64,
                            height: 64,
                            fit: BoxFit.cover,
                            semanticLabel: 'Загруженное фото контейнера для модератора',
                          ),
                        ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Row(
                          children: <Widget>[
                            const Icon(
                              Icons.check_circle_rounded,
                              size: 18,
                              color: AppColors.success,
                            ),
                            const SizedBox(width: AppSpacing.xxs),
                            Expanded(
                              child: Text(
                                'Снимок загружен и защищён',
                                style: textTheme.bodyMedium?.copyWith(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: _viewModel.clearSecretPhoto,
                        tooltip: 'Удалить фото контейнера',
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          color: AppColors.dangerDark,
                        ),
                      ),
                    ],
                  )
                else
                  OutlinedButton.icon(
                    onPressed: _viewModel.isUploadingSecretPhoto
                        ? null
                        : _pickSecretPhoto,
                    icon: _viewModel.isUploadingSecretPhoto
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: ExcludeSemantics(
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : const Icon(Icons.lock_outline_rounded, size: 18),
                    label: Text(
                      _viewModel.isUploadingSecretPhoto
                          ? 'Загрузка снимка...'
                          : 'Прикрепить фото контейнера',
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        TextField(
          controller: _hintController,
          onChanged: _viewModel.setHintText,
          maxLines: 3,
          maxLength: 1000,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: _viewModel.cacheFormat == CacheFormat.radiusRiddle
                ? 'Загадка или ориентир (обязательно)'
                : 'Ориентир на месте (необязательно)',
            hintText: _viewModel.cacheFormat == CacheFormat.radiusRiddle
                ? 'Опишите заметный ориентир, дерево, камень или загадку...'
                : 'Например: дупло у корней старой липы справа от тропы',
            filled: true,
            fillColor: AppColors.surfacePrimary,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),

        if (_viewModel.isTeaShelf) ...<Widget>[
          Semantics(
            header: true,
            child: Text('Данные чайной полки', style: textTheme.titleSmall),
          ),
          const SizedBox(height: AppSpacing.xs),
          TextField(
            controller: _venueNameController,
            onChanged: _viewModel.setShelfVenueName,
            maxLength: 150,
            decoration: InputDecoration(
              labelText: 'Название чайной / пространства (обязательно)',
              filled: true,
              fillColor: AppColors.surfacePrimary,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          TextField(
            controller: _venueAddressController,
            onChanged: _viewModel.setShelfVenueAddress,
            maxLength: 300,
            decoration: InputDecoration(
              labelText: 'Адрес (необязательно)',
              filled: true,
              fillColor: AppColors.surfacePrimary,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          TextField(
            controller: _venueHoursController,
            onChanged: _viewModel.setShelfHours,
            maxLength: 150,
            decoration: InputDecoration(
              labelText: 'Часы работы (необязательно)',
              hintText: 'Например: ежедневно 11:00–22:00',
              filled: true,
              fillColor: AppColors.surfacePrimary,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],

        TextField(
          controller: _descriptionController,
          onChanged: _viewModel.setDescription,
          maxLines: 2,
          maxLength: 1500,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: 'Заметка для путников (необязательно)',
            hintText: 'Как лучше подойти, где рядом попить чай...',
            filled: true,
            fillColor: AppColors.surfacePrimary,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        PhotoPickerStrip(
          photos: _viewModel.landmarkPhotos,
          maxPhotos: CreateCacheViewModel.maxLandmarkPhotos,
          isUploading: _viewModel.isUploadingLandmarkPhoto,
          uploadProgressText: _viewModel.landmarkUploadProgressText,
          helperText:
              'Публичные фото места и ориентира для поиска (не фотографируйте скрытое содержимое, если включён режим «Сюрприз»).',
          onPickSource: _pickLandmarkPhotos,
          onRemoveAt: _viewModel.removeLandmarkPhotoAt,
        ),
        const SizedBox(height: AppSpacing.xl),
      ],
    );
  }

  Widget _buildStepSafetyChecklist(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      padding: AppSpacing.screenListPadding,
      children: <Widget>[
        Container(
          padding: AppSpacing.cardPadding,
          decoration: BoxDecoration(
            color: AppColors.cacheSoft,
            borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
            border: Border.all(
              color: AppColors.cachePrimary.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Icon(
                Icons.shield_outlined,
                size: 24,
                color: AppColors.cacheDark,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Semantics(
                      header: true,
                      child: Text(
                        'Стандарт легального чайного контейнера',
                        style: textTheme.titleSmall?.copyWith(
                          color: AppColors.cacheDark,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      'Каждый тайник проходит проверку модератора перед публикацией на карте. Подтвердите все три правила:',
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        Card(
          child: Column(
            children: <Widget>[
              CheckboxListTile(
                value: _viewModel.checkRigidContainer,
                onChanged: (v) =>
                    _viewModel.setCheckRigidContainer(v == true),
                activeColor: AppColors.cachePrimary,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'Жёсткий контейнер с наружной запиской «Чайная почта • Бананада»',
                ),
                subtitle: const Text(
                  'Без фольги, изоленты, магнитных свёртков и закапывания в землю.',
                ),
              ),
              const Divider(height: 1),
              CheckboxListTile(
                value: _viewModel.checkLegalTeaOnly,
                onChanged: (v) => _viewModel.setCheckLegalTeaOnly(v == true),
                activeColor: AppColors.cachePrimary,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'Внутри только сухой чай или чайная посуда в герметичной упаковке',
                ),
                subtitle: const Text(
                  'Без скоропортящихся продуктов, жидкостей и любых запрещённых предметов.',
                ),
              ),
              const Divider(height: 1),
              CheckboxListTile(
                value: _viewModel.checkSafeZone,
                onChanged: (v) => _viewModel.setCheckSafeZone(v == true),
                activeColor: AppColors.cachePrimary,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'Безопасное место вне запретных и режимных зон',
                ),
                subtitle: const Text(
                  'Не рядом со школами, детскими садами, метро, вокзалами, гособъектами и закрытыми территориями.',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // Compact summary
        Card(
          child: Padding(
            padding: AppSpacing.cardPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Semantics(
                  header: true,
                  child: Text('Сводка тайника', style: textTheme.titleSmall),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text('Название: ${_viewModel.title.trim()}'),
                Text('Формат: ${_viewModel.cacheFormat.label}'),
                Text('Режим: ${_viewModel.cacheMode.label}'),
                if (_viewModel.isRadiusFormat)
                  Text('Радиус поиска: ${_viewModel.radiusMeters} м'),
                Text(
                  _viewModel.isSurprise
                      ? 'Содержимое: сюрприз (фото отправлено модератору)'
                      : 'Содержимое: ${_viewModel.publicContentDesc.trim()}',
                ),
              ],
            ),
          ),
        ),

        if (_viewModel.errorMessage != null) ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          Semantics(
            container: true,
            liveRegion: true,
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.dangerSoft,
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                border: Border.all(
                  color: AppColors.dangerDark.withValues(alpha: 0.4),
                ),
              ),
              child: Text(
                _viewModel.errorMessage!,
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.dangerDark,
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.xl),
      ],
    );
  }

  static String _formatDescription(CacheFormat format) {
    return switch (format) {
      CacheFormat.exactPoint =>
        'Точные координаты и текстовый ориентир для уверенного поиска.',
      CacheFormat.radiusPhoto =>
        'Круг 50..500 м на карте (центр смещён сервером) и фото ориентира.',
      CacheFormat.radiusRiddle =>
        'Круг 50..500 м и словесная загадка для азартного ориентирования.',
      CacheFormat.teaShelf =>
        'Безопасная чайная полка внутри дружественной чайной или клуба.',
    };
  }
}

class _FormatRadioCard extends StatelessWidget {
  const _FormatRadioCard({
    required this.title,
    required this.subtitle,
    required this.isSelected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: isSelected,
        child: Material(
          color: isSelected ? AppColors.cacheSoft : AppColors.surfacePrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            side: BorderSide(
              color: isSelected ? AppColors.cachePrimary : AppColors.borderSubtle,
              width: isSelected ? 1.6 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        isSelected
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_off_rounded,
                        color: isSelected
                            ? AppColors.cachePrimary
                            : AppColors.textMuted,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            title,
                            style: textTheme.titleSmall?.copyWith(
                              color: isSelected
                                  ? AppColors.cacheDark
                                  : AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(subtitle, style: textTheme.bodySmall),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
