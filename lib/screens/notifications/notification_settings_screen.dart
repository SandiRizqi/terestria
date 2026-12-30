import 'package:flutter/material.dart';
import '../../config/notification_topics.dart';
import '../../services/notification_topic_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/ui_feedback.dart';
import '../../widgets/common/template_parts.dart';

class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  State<NotificationSettingsScreen> createState() => _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState extends State<NotificationSettingsScreen> {
  final NotificationTopicService _topicService = NotificationTopicService();
  bool _isLoading = true;
  // Track topic yang sedang dalam proses toggle (untuk loading indicator per item)
  final Set<String> _togglingTopics = {};

  @override
  void initState() {
    super.initState();
    _initializeTopics();
  }

  Future<void> _initializeTopics() async {
    try {
      await _topicService.initialize();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(loggedErrorMessage('Could not load the notification settings', e, tag: 'NOTIF')),
            backgroundColor: AppTheme.errorFill,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _toggleTopic(NotificationTopic topic, bool value) async {
    setState(() {
      _togglingTopics.add(topic.id);
    });

    try {
      if (value) {
        await _topicService.subscribe(topic.id);
      } else {
        await _topicService.unsubscribe(topic.id);
      }
    } catch (e, st) {
      if (mounted) {
        showErrorFeedback(
            context, 'Could not change the "${topic.label}" notifications',
            error: e, stack: st, tag: 'NOTIF');
      }
    } finally {
      if (mounted) {
        setState(() {
          _togglingTopics.remove(topic.id);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBackground,
      appBar: templateAppBar(context, title: 'Notification Settings'),
      body: ContentWidth(child: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: EdgeInsets.only(top: 8, bottom: 8 + MediaQuery.paddingOf(context).bottom),
              children: [
                // Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Text(
                    'Choose which notifications you want to receive',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ),
                // Topic list
                ...defaultNotificationTopics.map((topic) {
                  final isSubscribed = _topicService.isSubscribed(topic.id);
                  final isToggling = _togglingTopics.contains(topic.id);

                  return TemplateGroupCard(
                    margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
                    child: SwitchListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      secondary: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: isSubscribed
                              ? AppTheme.primaryGreen.withValues(alpha: 0.12)
                              : AppTheme.borderColor,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: isToggling
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Icon(
                                topic.icon,
                                color: isSubscribed
                                    ? AppTheme.primaryText
                                    : AppTheme.textSecondary,
                                size: 24,
                              ),
                      ),
                      title: Text(
                        topic.label,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        topic.description,
                        style: TextStyle(
                          fontSize: 13,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      value: isSubscribed,
                      activeTrackColor: AppTheme.primaryGreen.withValues(alpha: 0.5),
                      activeColor: AppTheme.primaryGreen,
                      onChanged: isToggling
                          ? null
                          : (value) => _toggleTopic(topic, value),
                    ),
                  );
                }),
                // Footer info
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline, size: 16, color: AppTheme.textSecondary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Changes apply immediately. You can change this at any time.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            )),
    );
  }
}
