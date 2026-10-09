import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/auth_service.dart';
import '../../services/fcm_token_service.dart';
import '../../models/user_model.dart';
import '../../theme/app_theme.dart';
import '../../utils/ui_feedback.dart';
import '../../widgets/common/template_parts.dart';

class ProfileScreen extends StatefulWidget {
  /// Untuk test: sumber data user (bawaan [AuthService.getUser]).
  final Future<User?> Function()? loadUser;

  const ProfileScreen({super.key, this.loadUser});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final AuthService _authService = AuthService();
  final FCMTokenService _fcmTokenService = FCMTokenService();
  
  User? _user;
  String? _fcmToken;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadUserData();
  }

  Future<void> _loadUserData() async {
    setState(() {
      _isLoading = true;
    });

    try {
      // Get user data
      final user = await (widget.loadUser ?? _authService.getUser)();
      
      // Get FCM token if available
      String? fcmToken = _fcmTokenService.lastRegisteredToken;
      
      if (!mounted) return;
      setState(() {
        _user = user;
        _fcmToken = fcmToken;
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
            content: Text(loggedErrorMessage('Could not load the profile', e, tag: 'PROFILE')),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _copyToClipboard(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copied to clipboard'),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = _user;
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBackground,
      appBar: templateAppBar(context, title: 'Profile'),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : user == null
              ? const Center(
                  child: Text(
                    'No user data available',
                    style: TextStyle(
                      fontSize: 16,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadUserData,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                    children: [
                      // Profile Header
                      TemplateCard(
                        padding: const EdgeInsets.all(18),
                        child: Row(
                          children: [
                            InitialsAvatar(
                              name: user.fullName?.trim().isNotEmpty == true
                                  ? user.fullName!
                                  : user.username,
                              size: 64,
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    user.username,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                  if (user.fullName != null) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      user.fullName!,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Account Information Section
                      _buildSectionTitle('Account Information'),
                      _buildInfoCard(
                        icon: Icons.person_outline,
                        label: 'Username',
                        value: user.username,
                        onCopy: () =>
                            _copyToClipboard(user.username, 'Username'),
                      ),
                      if (user.email != null)
                        _buildInfoCard(
                          icon: Icons.email_outlined,
                          label: 'Email',
                          value: user.email!,
                          onCopy: () => _copyToClipboard(user.email!, 'Email'),
                        ),

                      if (user.token != null) ...[
                        _buildSectionTitle('Authentication'),
                        _buildInfoCard(
                          icon: Icons.key_outlined,
                          label: 'User Token',
                          value: _maskToken(user.token!),
                          onCopy: () =>
                              _copyToClipboard(user.token!, 'User Token'),
                          isSecret: true,
                        ),
                      ],

                      _buildSectionTitle('Notifications'),
                      _buildInfoCard(
                        icon: Icons.notifications_outlined,
                        label: 'Device Token',
                        value: _fcmToken != null ? _maskToken(_fcmToken!) : '-',
                        onCopy: _fcmToken != null
                            ? () => _copyToClipboard(_fcmToken!, 'Device Token')
                            : null,
                        isSecret: _fcmToken != null,
                        status: _fcmToken != null ? 'Active' : null,
                        statusColor:
                            _fcmToken != null ? AppTheme.primaryGreen : null,
                      ),
                    ],
                  ),
                ),
    );
  }

  /// Judul kelompok kecil berhuruf kapital (gaya template).
  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.8,
          color: AppTheme.textSecondary,
        ),
      ),
    );
  }

  Widget _buildInfoCard({
    required IconData icon,
    required String label,
    required String value,
    VoidCallback? onCopy,
    bool isSecret = false,
    String? status,
    Color? statusColor,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TemplateCard(
        child: Row(
          children: [
            IconTile(icon: icon, color: AppTheme.primaryGreen, size: 44),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          label,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (status != null) ...[
                        const SizedBox(width: 8),
                        StatusPill(
                          label: status,
                          color: statusColor ?? AppTheme.textSecondary,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 15,
                      color: AppTheme.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontFamily: isSecret ? 'monospace' : null,
                    ),
                  ),
                ],
              ),
            ),
            if (onCopy != null)
              IconButton(
                icon: const Icon(Icons.copy_rounded, size: 20),
                color: AppTheme.textSecondary,
                onPressed: onCopy,
                tooltip: 'Copy',
              ),
          ],
        ),
      ),
    );
  }

  String _maskToken(String token) {
    if (token.length <= 8) return token;
    return '${token.substring(0, 4)}...${token.substring(token.length - 4)}';
  }
}
