import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/mail_models.dart';

/// Rich mailbox row used on the dashboard and inbox list.
class MailListTile extends StatelessWidget {
  const MailListTile({
    super.key,
    required this.message,
    required this.onTap,
    this.onToggleStar,
    this.showSenderAsMe = false,
    this.meLabel = 'me',
  });

  final EmailMessage message;
  final VoidCallback onTap;
  final VoidCallback? onToggleStar;
  final bool showSenderAsMe;
  final String meLabel;

  static const List<Color> _avatarPalette = <Color>[
    Color(0xFF1F5FBF),
    Color(0xFF0E9F8A),
    Color(0xFF6D4AE0),
    Color(0xFFD97706),
    Color(0xFFC2417A),
    Color(0xFF0B7A9B),
  ];

  @override
  Widget build(BuildContext context) {
    final bool unread = !message.isRead;
    final String senderName = showSenderAsMe
        ? 'To: ${message.to.isEmpty ? '(no recipient)' : message.to.map((MailAddress a) => a.displayName).join(', ')}'
        : message.from.displayName;
    final Color avatarColor = _avatarPalette[
        message.from.email.hashCode.abs() % _avatarPalette.length];
    final BorderRadius radius = BorderRadius.circular(20);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: unread ? const Color(0xFFF8FBFF) : AppColors.surface,
          borderRadius: radius,
          border: Border.all(
            color: unread ? const Color(0xFFD5E4F8) : AppColors.border,
          ),
          boxShadow: unread ? AppColors.softShadow(opacity: 0.035) : null,
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 13, 8, 13),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      CircleAvatar(
                        radius: 21,
                        backgroundColor: avatarColor.withValues(alpha: 0.13),
                        child: Text(
                          message.from.initial,
                          style: TextStyle(
                            color: avatarColor,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      if (unread)
                        Positioned(
                          right: -1,
                          top: -1,
                          child: Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppColors.surface,
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                senderName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight:
                                      unread ? FontWeight.w800 : FontWeight.w600,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              AppFormatters.mailListTime(message.timestamp),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight:
                                    unread ? FontWeight.w800 : FontWeight.w500,
                                color: unread
                                    ? AppColors.primary
                                    : AppColors.muted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                message.displaySubject,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight:
                                      unread ? FontWeight.w700 : FontWeight.w500,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                            if (message.hasAttachments)
                              const Padding(
                                padding: EdgeInsets.only(left: 6),
                                child: Icon(
                                  Icons.attach_file_rounded,
                                  size: 15,
                                  color: AppColors.muted,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          message.snippet.replaceAll(RegExp(r'\s+'), ' ').trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 2),
                  IconButton(
                    onPressed: onToggleStar,
                    visualDensity: VisualDensity.compact,
                    tooltip: message.isStarred ? 'Unstar' : 'Star',
                    icon: Icon(
                      message.isStarred
                          ? Icons.star_rounded
                          : Icons.star_border_rounded,
                      color: message.isStarred
                          ? AppColors.amber
                          : AppColors.faint,
                      size: 22,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
