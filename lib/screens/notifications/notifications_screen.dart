import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/database_service.dart';
import '../../services/notification_event_service.dart';
import '../../services/notification_sync_service.dart';
import '../../services/push_dispatcher.dart';
import '../../models/notification_model.dart';
import '../../theme/app_theme.dart';
import 'notification_settings_screen.dart';
import 'notification_map_screen.dart';
import '../../utils/ui_feedback.dart';
import '../../widgets/common/template_parts.dart';
import '../../widgets/gnss/phone_rtk_reminder.dart';
import '../../widgets/common/modal_parts.dart';

class NotificationsScreen extends StatefulWidget {
  /// Untuk test: muat daftar & jumlah belum dibaca (bawaan dari DB) dan
  /// tarik inbox server (bawaan [NotificationSyncService.sync]).
  final Future<List<NotificationModel>> Function()? loadNotifications;
  final Future<int> Function()? loadUnreadCount;
  final Future<int> Function()? syncInbox;

  const NotificationsScreen({
    super.key,
    this.loadNotifications,
    this.loadUnreadCount,
    this.syncInbox,
  });

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final DatabaseService _databaseService = DatabaseService();
  final NotificationEventService _notificationEventService = NotificationEventService();
  final NotificationSyncService _syncService = NotificationSyncService();
  List<NotificationModel> _notifications = [];
  bool _isLoading = true;
  int _unreadCount = 0;

  @override
  void initState() {
    super.initState();
    _loadNotifications();
    // Tarik inbox server saat layar dibuka (menambal push yang tertunda).
    (widget.syncInbox ?? _syncService.sync)().then((added) {
      if (added > 0 && mounted) _loadNotifications();
    });
  }

  /// Sinkron server lalu muat ulang (dipakai pull-to-refresh).
  Future<void> _syncAndReload() async {
    await (widget.syncInbox ?? _syncService.sync)();
    await _loadNotifications();
  }

  Future<void> _loadNotifications() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final notifications = await (widget.loadNotifications ??
          _databaseService.loadNotifications)();
      final unreadCount = await (widget.loadUnreadCount ??
          _databaseService.getUnreadNotificationCount)();
      if (!mounted) return;

      setState(() {
        _notifications = notifications;
        _unreadCount = unreadCount;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(loggedErrorMessage('Could not load the notifications', e, tag: 'NOTIF')),
            backgroundColor: AppTheme.errorFill,
          ),
        );
      }
    }
  }

  Future<void> _markAsRead(NotificationModel notification) async {
    if (notification.isRead) return;

    try {
      await _databaseService.markNotificationAsRead(notification.id);
      await _loadNotifications();
      // Rekonsiliasi read ke server (best-effort) agar sinkron antar device.
      _syncService.markReadOnServer(notification.data?['server_id']?.toString());

      // Notify listeners that notification was read
      _notificationEventService.notifyNotificationRead();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(loggedErrorMessage('Could not mark the notification as read', e, tag: 'NOTIF')),
            backgroundColor: AppTheme.errorFill,
          ),
        );
      }
    }
  }

  Future<void> _markAllAsRead() async {
    if (_unreadCount == 0) return;

    try {
      await _databaseService.markAllNotificationsAsRead();
      await _loadNotifications();
      
      // Notify listeners that all notifications were read
      _notificationEventService.notifyAllRead();
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('All notifications marked as read'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(loggedErrorMessage('Could not mark all notifications as read', e, tag: 'NOTIF')),
            backgroundColor: AppTheme.errorFill,
          ),
        );
      }
    }
  }

  Future<void> _deleteNotification(NotificationModel notification) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AppAlertDialog(
        title: const Text('Delete Notification'),
        content: const Text('Are you sure you want to delete this notification?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AppTheme.errorText),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await _databaseService.deleteNotification(notification.id);
        await _loadNotifications();
        
        // Notify listeners that notification was deleted
        _notificationEventService.notifyNotificationDeleted();
        
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Notification deleted'),
              duration: Duration(seconds: 2),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(loggedErrorMessage('Could not delete the notification', e, tag: 'NOTIF')),
              backgroundColor: AppTheme.errorFill,
            ),
          );
        }
      }
    }
  }

  Future<void> _deleteAllNotifications() async {
    if (_notifications.isEmpty) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AppAlertDialog(
        title: const Text('Delete All Notifications'),
        content: const Text('Are you sure you want to delete all notifications? This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AppTheme.errorText),
            child: const Text('Delete All'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await _databaseService.deleteAllNotifications();
        await _loadNotifications();
        
        // Notify listeners that all notifications were deleted
        _notificationEventService.notifyAllDeleted();
        
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('All notifications deleted'),
              duration: Duration(seconds: 2),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(loggedErrorMessage('Could not delete the notifications', e, tag: 'NOTIF')),
              backgroundColor: AppTheme.errorFill,
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBackground,
      appBar: templateAppBar(
        context,
        title: 'Notifications',
        actions: [
          if (_unreadCount > 0)
            TileIconButton(
              icon: Icons.done_all,
              onPressed: _markAllAsRead,
              tooltip: 'Mark all as read',
            ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            onSelected: (value) {
              if (value == 'delete_all') {
                _deleteAllNotifications();
              } else if (value == 'settings') {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const NotificationSettingsScreen(),
                  ),
                );
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'settings',
                child: Row(
                  children: [
                    Icon(
                      Icons.tune,
                      color: AppTheme.textPrimary,
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    const Flexible(child: Text('Notification Settings')),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              PopupMenuItem(
                value: 'delete_all',
                enabled: _notifications.isNotEmpty,
                child: Row(
                  children: [
                    Icon(
                      Icons.delete_sweep,
                      color: _notifications.isNotEmpty ? AppTheme.errorText : AppTheme.textSecondary,
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                      'Delete All',
                      style: TextStyle(
                        color: _notifications.isNotEmpty ? AppTheme.errorText : AppTheme.textSecondary,
                      ),
                    ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ContentWidth(child: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _notifications.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const IconTile(
                        icon: Icons.notifications_none_rounded,
                        color: AppTheme.primaryGreen,
                        size: 80,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'No notifications yet',
                        style: TextStyle(
                          fontSize: 18,
                          color: AppTheme.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'You\'ll see notifications here when you receive them',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppTheme.textSecondary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                )
              // Bawah tidak dipotong SafeArea: daftar bergulir sampai tepi layar, dan padding
              // bawahnya menjaga baris terakhir tetap di atas garis home iPhone.
              : SafeArea(
                  bottom: false,
                  child: RefreshIndicator(
                    onRefresh: _syncAndReload,
                    child: ListView.builder(
                      padding: EdgeInsets.only(
                          top: 4, bottom: 8 + MediaQuery.paddingOf(context).bottom),
                      itemCount: _notifications.length + 1,
                      itemBuilder: (context, index) {
                        if (index == 0) {
                          // Jumlah belum dibaca (dulu subjudul AppBar hijau).
                          return _unreadCount > 0
                              ? Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(20, 0, 20, 6),
                                  child: Text(
                                    '$_unreadCount unread',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink();
                        }
                        return _buildNotificationItem(
                            _notifications[index - 1]);
                      },
                    ),
                  ),
                )),
    );
  }

  Widget _buildNotificationItem(NotificationModel notification) {
    final timeAgo = _formatTimeAgo(notification.receivedAt);
    
    return Dismissible(
      key: Key(notification.id),
      direction: DismissDirection.endToStart,
      background: Container(
        color: AppTheme.errorFill,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(
          Icons.delete,
          color: Colors.white,
          size: 32,
        ),
      ),
      confirmDismiss: (direction) async {
        return await showDialog<bool>(
          context: context,
          builder: (context) => AppAlertDialog(
            title: const Text('Delete Notification'),
            content: const Text('Are you sure you want to delete this notification?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                style: TextButton.styleFrom(foregroundColor: AppTheme.errorText),
                child: const Text('Delete'),
              ),
            ],
          ),
        );
      },
      onDismissed: (direction) async {
        await _databaseService.deleteNotification(notification.id);
        setState(() {
          _notifications.removeWhere((n) => n.id == notification.id);
        });
        
        // Notify listeners that notification was deleted
        _notificationEventService.notifyNotificationDeleted();
        
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Notification deleted'),
            duration: Duration(seconds: 2),
          ),
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
        // Belum dibaca = garis hijau (seperti sebelumnya).
        child: TemplateCard(
          selected: !notification.isRead,
          onTap: () {
            _markAsRead(notification);
            _showNotificationDetail(notification);
          },
          padding: const EdgeInsets.fromLTRB(14, 14, 4, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(
                icon: Icons.notifications,
                color: notification.isRead
                    ? AppTheme.textSecondary
                    : AppTheme.primaryGreen,
                size: 44,
              ),
              const SizedBox(width: 12),
              // Content
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (!notification.isRead)
                          Container(
                            width: 8,
                            height: 8,
                            margin: const EdgeInsets.only(right: 8),
                            decoration: const BoxDecoration(
                              color: AppTheme.primaryGreen,
                              shape: BoxShape.circle,
                            ),
                          ),
                        Expanded(
                          child: Text(
                            notification.title,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: notification.isRead
                                  ? FontWeight.w600
                                  : FontWeight.w800,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      notification.body,
                      style: TextStyle(
                        fontSize: 14,
                        color: notification.isRead
                            ? AppTheme.textSecondary
                            : AppTheme.textPrimary,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          Icons.access_time,
                          size: 14,
                          color: AppTheme.textSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          timeAgo,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              // Delete button
              IconButton(
                icon: const Icon(Icons.close, size: 20),
                color: AppTheme.textSecondary,
                onPressed: () => _deleteNotification(notification),
                tooltip: 'Delete',
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showNotificationDetail(NotificationModel notification) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        expand: false,
        builder: (context, scrollController) => Container(
          
          child: ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(modalPadding, 0, modalPadding, modalPadding),
            children: [
              const SheetHandle(),
              // Icon
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.primaryGreen.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.notifications,
                  color: AppTheme.primaryText,
                  size: 28,
                ),
              ),
              const SizedBox(height: 10),
              // Title
              Text(
                notification.title,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.textPrimary,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              // Time
              Text(
                DateFormat('EEEE, dd MMMM yyyy • HH:mm').format(notification.receivedAt),
                style: TextStyle(
                  fontSize: 14,
                  color: AppTheme.textSecondary,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              // Body
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppTheme.inputBackground,
                  borderRadius: BorderRadius.circular(AppTheme.borderRadiusMedium),
                ),
                child: Text(
                  notification.body,
                  style: TextStyle(
                    fontSize: 16,
                    color: AppTheme.textPrimary,
                    height: 1.5,
                  ),
                ),
              ),
              // Rich content from data
              if (notification.data != null && notification.data!.isNotEmpty) ...[
                const SizedBox(height: 24),
                // Image preview
                if (notification.data!.containsKey('image')) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppTheme.borderRadiusMedium),
                    child: Image.network(
                      notification.data!['image'].toString(),
                      fit: BoxFit.cover,
                      width: double.infinity,
                      loadingBuilder: (context, child, loadingProgress) {
                        if (loadingProgress == null) return child;
                        return Container(
                          height: 200,
                          color: AppTheme.inputBackground,
                          child: Center(
                            child: CircularProgressIndicator(
                              value: loadingProgress.expectedTotalBytes != null
                                  ? loadingProgress.cumulativeBytesLoaded /
                                      loadingProgress.expectedTotalBytes!
                                  : null,
                            ),
                          ),
                        );
                      },
                      errorBuilder: (context, error, stackTrace) {
                        return Container(
                          height: 120,
                          decoration: BoxDecoration(
                            color: AppTheme.errorColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(AppTheme.borderRadiusMedium),
                          ),
                          child: Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.broken_image, color: AppTheme.errorText, size: 32),
                                const SizedBox(height: 8),
                                Text('Could not load the image',
                                    style: TextStyle(color: AppTheme.errorText, fontSize: 12)),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                // Link button
                if (notification.data!.containsKey('link')) ...[
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        var linkStr = notification.data!['link'].toString().trim();
                        // Auto-add scheme if missing
                        if (!linkStr.startsWith('http://') && !linkStr.startsWith('https://')) {
                          linkStr = 'https://$linkStr';
                        }
                        final url = Uri.tryParse(linkStr);
                        if (url != null) {
                          try {
                            await launchUrl(url, mode: LaunchMode.externalApplication);
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(loggedErrorMessage('Could not open the link', e, tag: 'NOTIF')),
                                  backgroundColor: AppTheme.errorFill,
                                ),
                              );
                            }
                          }
                        } else {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('The link is not valid'),
                                backgroundColor: AppTheme.errorFill,
                              ),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('Open link'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.infoText,
                        side: const BorderSide(color: AppTheme.primaryBlue),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                // Notifikasi tentang titik (tasks/spec-sync-notify-refresh.md).
                if (PushDispatcher.recordId(notification.data!) != null) ...[
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        PushDispatcher.instance.onOpened(notification.data!);
                      },
                      icon: const Icon(Icons.place_rounded),
                      label: const Text('Open point'),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if (PushDispatcher.assignmentId(notification.data!) != null) ...[
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        PushDispatcher.instance.onOpened(notification.data!);
                      },
                      icon: const Icon(Icons.assignment_rounded),
                      label: const Text('Open assignment'),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if (PushDispatcher.groupProjectId(notification.data!) != null) ...[
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        PushDispatcher.instance.onOpened(notification.data!);
                      },
                      icon: const Icon(Icons.folder_open_rounded),
                      label: const Text('Open project'),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                // Map button — hanya bila ada geometri (GeoJSON) non-kosong,
                // supaya tak membuka peta tanpa data (defensif).
                if ((notification.data!['map']?.toString().isNotEmpty ?? false)) ...[
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () async {
                        Navigator.pop(context);
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => NotificationMapScreen(
                              geoJsonData: notification.data!['map'].toString(),
                              title: notification.title,
                            ),
                          ),
                        );
                        if (mounted) remindPhoneRtkStillOn(this.context);
                      },
                      icon: const Icon(Icons.map),
                      label: const Text('View on map'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.primaryGreen,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                // Other data (fallback key-value display)
                ..._buildOtherDataEntries(notification.data!),
              ],
              const SizedBox(height: 24),
              // Actions
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        _deleteNotification(notification);
                      },
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Delete'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.errorText,
                        side: const BorderSide(color: AppTheme.errorColor),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.primaryGreen,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const Text('Close'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        ),
      ),
    );
  }

  /// Build key-value entries for data keys that are NOT image/link/map
  List<Widget> _buildOtherDataEntries(Map<String, dynamic> data) {
    final richKeys = {'image', 'link', 'map'};
    final otherEntries = data.entries.where((e) => !richKeys.contains(e.key)).toList();
    if (otherEntries.isEmpty) return [];

    return [
      Text(
        'Additional Data',
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: AppTheme.textPrimary,
        ),
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppTheme.inputBackground,
          borderRadius: BorderRadius.circular(AppTheme.borderRadiusMedium),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: otherEntries.map((entry) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${entry.key}: ',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      entry.value.toString(),
                      style: TextStyle(
                        fontSize: 14,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
        ),
      ),
    ];
  }

  String _formatTimeAgo(DateTime dateTime) {
    final now = DateTime.now();
    final difference = now.difference(dateTime);

    if (difference.inSeconds < 60) {
      return 'Just now';
    } else if (difference.inMinutes < 60) {
      return '${difference.inMinutes}m ago';
    } else if (difference.inHours < 24) {
      return '${difference.inHours}h ago';
    } else if (difference.inDays < 7) {
      return '${difference.inDays}d ago';
    } else {
      return DateFormat('dd MMM yyyy').format(dateTime);
    }
  }
}
