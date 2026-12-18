import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/data/services/location_service.dart';
import 'package:bananada/data/services/photo_upload_service.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/widgets/auth_email_otp_sheet.dart';
import 'package:bananada/ui/features/auth/view_models/auth_view_model.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:bananada/ui/features/point_create/view_models/create_point_view_model.dart';
import 'package:bananada/ui/features/point_create/widgets/create_step_details.dart';
import 'package:bananada/ui/features/point_create/widgets/create_step_location.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

/// Optional arguments passed when pushing `/create-point`.
final class CreatePointArgs {
  const CreatePointArgs({
    this.initialCenter,
    this.initialIsPrivate = false,
  });

  final LatLng? initialCenter;
  final bool initialIsPrivate;
}

/// 2-step 15-second wizard for creating a new tea spot or spring (`S05`).
class CreatePointScreen extends StatefulWidget {
  const CreatePointScreen({
    required this.mapViewModel,
    required this.authViewModel,
    required this.pointRepository,
    required this.photoUploadService,
    required this.locationService,
    this.initialArgs,
    this.tileProvider,
    super.key,
  });

  final MapViewModel mapViewModel;
  final AuthViewModel authViewModel;
  final PointRepository pointRepository;
  final PhotoUploadService photoUploadService;
  final LocationService locationService;
  final CreatePointArgs? initialArgs;
  final TileProvider? tileProvider;

  @override
  State<CreatePointScreen> createState() => _CreatePointScreenState();
}

class _CreatePointScreenState extends State<CreatePointScreen> {
  late final CreatePointViewModel _viewModel;
  final MapController _mapController = MapController();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _ppmController = TextEditingController();
  final TextEditingController _phController = TextEditingController();
  final TextEditingController _measurementNotesController =
      TextEditingController();
  final TextEditingController _teaNameController = TextEditingController();
  final TextEditingController _teaReviewNotesController =
      TextEditingController();

  @override
  void initState() {
    super.initState();
    final initialCenter = widget.initialArgs?.initialCenter ??
        widget.mapViewModel.userLocation ??
        MapViewModel.defaultCenter;

    _viewModel = CreatePointViewModel(
      pointRepository: widget.pointRepository,
      photoUploadService: widget.photoUploadService,
      locationService: widget.locationService,
      initialCoordinates: initialCenter,
      initialIsPrivate: widget.initialArgs?.initialIsPrivate ?? false,
    );

    if (widget.authViewModel.isSignedIn && !_viewModel.isPrivate) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _viewModel.scheduleDuplicateCheck(delay: Duration.zero);
        }
      });
    }
  }

  @override
  void dispose() {
    _viewModel.dispose();
    _mapController.dispose();
    _titleController.dispose();
    _descriptionController.dispose();
    _ppmController.dispose();
    _phController.dispose();
    _measurementNotesController.dispose();
    _teaNameController.dispose();
    _teaReviewNotesController.dispose();
    super.dispose();
  }

  Future<void> _handleSnapGps() async {
    final result = await _viewModel.snapToUserGps();
    if (!mounted) {
      return;
    }
    if (result.isSuccess && result.coordinates != null) {
      _mapController.move(result.coordinates!, 16.0);
    } else if (result.errorMessage != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(result.errorMessage!)));
    }
  }

  Future<void> _handlePickPhoto(ImageSource source) async {
    final authed = await AuthEmailOtpSheet.ensureAuthenticated(
      context,
      authViewModel: widget.authViewModel,
      reasonText: 'Войдите по Email, чтобы прикреплять фотографии к точкам.',
    );
    if (!authed || !mounted) {
      return;
    }

    final error = await _viewModel.pickAndUploadPhoto(
      source: source,
      accessToken: widget.authViewModel.accessToken,
    );
    if (error != null && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _handleSubmit() async {
    final validation = _viewModel.validateForm();
    if (validation != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(validation)));
      return;
    }

    final authed = await AuthEmailOtpSheet.ensureAuthenticated(
      context,
      authViewModel: widget.authViewModel,
      reasonText: 'Войдите по Email, чтобы сохранить точку на карте.',
    );
    if (!authed || !mounted) {
      return;
    }

    final createdId = await _viewModel.submit();
    if (!mounted) {
      return;
    }
    if (createdId == null) {
      final err = _viewModel.errorMessage;
      if (err != null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(err)));
      }
      return;
    }

    final createdCoords = _viewModel.coordinates;
    final parsedPpm = _viewModel.category == PointCategory.spring
        ? int.tryParse(_viewModel.ppmText.trim())
        : null;
    final parsedPh = _viewModel.category == PointCategory.spring
        ? double.tryParse(_viewModel.phText.trim().replaceAll(',', '.'))
        : null;
    final optimisticPoint = MapPoint(
      id: createdId,
      category: _viewModel.category,
      title: _viewModel.title.trim(),
      lat: createdCoords.latitude,
      lng: createdCoords.longitude,
      updatedAt: DateTime.now().toUtc(),
      visibility: _viewModel.isPrivate ? 'private' : 'public',
      latestPpm: parsedPpm,
      latestPh: parsedPh,
      heatLevel:
          _viewModel.category == PointCategory.spot ? _viewModel.heatLevel : null,
      silenceLevel: _viewModel.category == PointCategory.spot
          ? _viewModel.silenceLevel
          : null,
      coverThumbPath: _viewModel.photos.isNotEmpty
          ? _viewModel.photos.first.thumbPath
          : null,
      description: _viewModel.description.trim().isEmpty
          ? null
          : _viewModel.description.trim(),
    );

    widget.mapViewModel.insertOrUpdateLocalPoint(optimisticPoint);
    widget.mapViewModel.focusOnPoint(optimisticPoint);
    // Refresh live viewport & private points in background.
    widget.mapViewModel.loadPoints(
      minLng: (createdCoords.longitude - 0.5).clamp(-180.0, 180.0),
      minLat: (createdCoords.latitude - 0.5).clamp(-85.0, 85.0),
      maxLng: (createdCoords.longitude + 0.5).clamp(-180.0, 180.0),
      maxLat: (createdCoords.latitude + 0.5).clamp(-85.0, 85.0),
    );
    widget.mapViewModel.loadMyPrivatePoints(widget.pointRepository);

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            _viewModel.isPrivate
                ? 'Личная точка «${optimisticPoint.title}» сохранена.'
                : 'Точка «${optimisticPoint.title}» опубликована на карте!',
          ),
        ),
      );

    // Replace wizard route with the newly created point detail screen.
    context.pushReplacement('/point/$createdId', extra: optimisticPoint);
  }

  void _openDuplicate(NearbyDuplicate dup) {
    context.push('/point/${dup.id}');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, _) {
        final isStepOne = _viewModel.currentStep == 0;

        return Scaffold(
          appBar: AppBar(
            title: Text(
              isStepOne ? 'Новая точка (1/2)' : 'Детали точки (2/2)',
            ),
            leading: IconButton(
              onPressed: () {
                if (!isStepOne) {
                  _viewModel.setStep(0);
                } else {
                  context.pop();
                }
              },
              tooltip: isStepOne ? 'Закрыть' : 'Вернуться к карте',
              icon: Icon(
                isStepOne ? Icons.close_rounded : Icons.arrow_back_rounded,
              ),
            ),
          ),
          body: Column(
            children: <Widget>[
              LinearProgressIndicator(
                value: isStepOne ? 0.5 : 1.0,
                minHeight: AppSpacing.xxs,
                semanticsLabel: isStepOne
                    ? 'Шаг 1 из 2: выбор места'
                    : 'Шаг 2 из 2: детали точки',
                backgroundColor: AppColors.borderSubtle,
                color: _viewModel.category == PointCategory.spring
                    ? AppColors.springPrimary
                    : AppColors.spotPrimary,
              ),
              Expanded(
                child: isStepOne
                    ? CreateStepLocation(
                        viewModel: _viewModel,
                        mapController: _mapController,
                        tileUrl: widget.mapViewModel.safeTileUrl,
                        tileProvider: widget.tileProvider,
                        onSnapGps: _handleSnapGps,
                        onOpenDuplicate: _openDuplicate,
                        onOpenCreateCache: () => context.pushReplacement(
                          '/create-cache',
                          extra: _viewModel.coordinates,
                        ),
                      )
                    : CreateStepDetails(
                        viewModel: _viewModel,
                        titleController: _titleController,
                        descriptionController: _descriptionController,
                        ppmController: _ppmController,
                        phController: _phController,
                        measurementNotesController: _measurementNotesController,
                        teaNameController: _teaNameController,
                        teaReviewNotesController: _teaReviewNotesController,
                        onPickPhoto: _handlePickPhoto,
                      ),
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
                child: isStepOne
                    ? FilledButton.icon(
                        onPressed: () => _viewModel.setStep(1),
                        icon: const Icon(Icons.arrow_forward_rounded, size: 20),
                        label: const Text('Далее: название и фото'),
                      )
                    : Row(
                        children: <Widget>[
                          OutlinedButton(
                            onPressed: _viewModel.isSubmitting
                                ? null
                                : () => _viewModel.setStep(0),
                            child: const Text('Назад'),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: (_viewModel.isSubmitting ||
                                      _viewModel.isUploadingPhoto)
                                  ? null
                                  : _handleSubmit,
                              style: FilledButton.styleFrom(
                                backgroundColor:
                                    _viewModel.category == PointCategory.spring
                                        ? AppColors.springPrimary
                                        : AppColors.spotPrimary,
                              ),
                              icon: _viewModel.isSubmitting
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppColors.surfacePrimary,
                                      ),
                                    )
                                  : const Icon(Icons.check_rounded, size: 20),
                              label: Text(
                                _viewModel.isPrivate
                                    ? 'Сохранить себе'
                                    : 'Опубликовать',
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
}
