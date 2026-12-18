import 'package:bananada/core/utils/russian_date_format.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/widgets/nav_icon.dart';
import 'package:material_ui/material_ui.dart';

/// Community comments list with inline composer and soft-delete for own items.
class CommentsSection extends StatefulWidget {
  const CommentsSection({
    required this.comments,
    required this.isDemoPoint,
    required this.isMutating,
    required this.onSubmitComment,
    required this.onDeleteComment,
    super.key,
  });

  final List<PointComment> comments;
  final bool isDemoPoint;
  final bool isMutating;
  final Future<bool> Function(String text) onSubmitComment;
  final ValueChanged<PointComment> onDeleteComment;

  @override
  State<CommentsSection> createState() => _CommentsSectionState();
}

class _CommentsSectionState extends State<CommentsSection> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      return;
    }
    final ok = await widget.onSubmitComment(text);
    if (ok && mounted) {
      _controller.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: AppSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(
                  Icons.chat_bubble_outline_rounded,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Комментарии (${widget.comments.length})',
                      style: textTheme.titleMedium,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            if (widget.comments.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Text(
                  'Комментариев пока нет. Поделитесь заметкой о дороге или состоянии места.',
                  style: textTheme.bodySmall,
                ),
              )
            else ...<Widget>[
              for (var i = 0; i < widget.comments.length; i++) ...<Widget>[
                if (i > 0) const Divider(),
                _CommentTile(
                  comment: widget.comments[i],
                  onDelete: () => widget.onDeleteComment(widget.comments[i]),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
            ],
            if (!widget.isDemoPoint)
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      enabled: !widget.isMutating,
                      minLines: 1,
                      maxLines: 3,
                      maxLength: 1000,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: 'Комментарий',
                        hintText: 'Написать комментарий...',
                        counterText: '',
                        filled: true,
                        fillColor: AppColors.bgCanvas,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                          vertical: AppSpacing.sm,
                        ),
                        border: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusMd),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  IconButton.filled(
                    onPressed: widget.isMutating ? null : _send,
                    tooltip: 'Отправить комментарий',
                    style: IconButton.styleFrom(
                      backgroundColor: AppColors.spotPrimary,
                      foregroundColor: AppColors.surfacePrimary,
                      minimumSize: const Size(48, 48),
                    ),
                    icon: const Icon(Icons.send_rounded, size: 20),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({
    required this.comment,
    required this.onDelete,
  });

  final PointComment comment;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              NavSvgIcon(
                assetPath: comment.authorTrust.svgAssetPath,
                size: 18,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      comment.authorName ?? 'Участник',
                      style: textTheme.titleSmall,
                    ),
                    Text(
                      RussianDateFormat.dateOnly(comment.createdAt),
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (comment.isMine)
                IconButton(
                  onPressed: onDelete,
                  tooltip:
                      'Удалить свой комментарий от ${RussianDateFormat.dateOnly(comment.createdAt)}',
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: AppColors.textMuted,
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            comment.body,
            style: textTheme.bodyMedium?.copyWith(color: AppColors.textPrimary),
          ),
        ],
      ),
    );
  }
}
