import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/music_models.dart';
import '../../core/settings/app_settings.dart';
import '../../design_system/flow_theme.dart';
import '../../design_system/glass_surface.dart';
import '../library/login_sheet.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({
    super.key,
    required this.bottomClearance,
  });

  final double bottomClearance;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  late final TextEditingController _apiController;

  @override
  void initState() {
    super.initState();
    _apiController = TextEditingController(
      text: ref.read(appSettingsProvider).customApiBaseUrl,
    );
  }

  @override
  void dispose() {
    _apiController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final notifier = ref.read(appSettingsProvider.notifier);
    final isWide = MediaQuery.sizeOf(context).width >= FlowTheme.compactBreakpoint;
    final hPad = isWide ? FlowTheme.spacePage : FlowTheme.spacePhonePage;

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        hPad,
        isWide ? 22 : 16,
        hPad,
        widget.bottomClearance,
      ),
      children: [
        Text('设置', style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 18),

        // 1. Account & Backend Section
        _sectionTitle(context, '网易云音乐与音源连接'),
        GlassSurface(
          borderRadius: BorderRadius.circular(FlowTheme.radiusPanel),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: FlowTheme.accent.withValues(alpha: 0.16),
                  backgroundImage: settings.accountProfile?.avatarUrl != null
                      ? NetworkImage(settings.accountProfile!.avatarUrl!)
                      : null,
                  child: settings.accountProfile?.avatarUrl == null
                      ? const Icon(
                          Icons.person_rounded,
                          color: FlowTheme.accent,
                        )
                      : null,
                ),
                title: Text(
                  settings.accountProfile?.nickname ?? '未登录网易云账号',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  settings.isLoggedIn
                      ? '当前通过纯 Dart 原生加密直连'
                      : '访客模式可正常搜索、听推荐与看歌词；登录可解锁 VIP 与个人歌单',
                ),
                trailing: settings.isLoggedIn
                    ? OutlinedButton(
                        onPressed: notifier.logout,
                        child: const Text('退出'),
                      )
                    : FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: FlowTheme.accent,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => NeteaseLoginSheet.show(context),
                        child: const Text('登录'),
                      ),
              ),
              const Divider(height: 24),
              const Text(
                '可选自定义 NeteaseCloudMusicApi 兜底地址',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
              ),
              const SizedBox(height: 4),
              Text(
                '留空默认使用内置 Weapi / Eapi 加密直连（无需部署任何服务）；如填写自建服务地址（如 http://127.0.0.1:3000），直连异常时将自动走该接口兜底。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _apiController,
                      decoration: InputDecoration(
                        hintText: '留空即纯内置直连（可选填 https://api.example.com）',
                        isDense: true,
                        filled: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.tonal(
                    onPressed: () async {
                      await notifier.setCustomApiBaseUrl(_apiController.text);
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            _apiController.text.trim().isEmpty
                                ? '已恢复纯内置加密直连模式'
                                : '已保存兜底 API 地址',
                          ),
                        ),
                      );
                    },
                    child: const Text('保存'),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 24),
        _sectionTitle(context, '播放与期望音质'),
        GlassSurface(
          borderRadius: BorderRadius.circular(FlowTheme.radiusPanel),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '默认期望音质（音源不足时自动向下兼容）',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final q in AudioQualityLevel.values)
                    ChoiceChip(
                      label: Text('${q.label} (${q.badge})'),
                      selected: settings.preferredQuality == q,
                      selectedColor: FlowTheme.accent,
                      showCheckmark: false,
                      labelStyle: TextStyle(
                        color: settings.preferredQuality == q
                            ? Colors.white
                            : null,
                        fontWeight: FontWeight.w600,
                      ),
                      onSelected: (_) => notifier.setPreferredQuality(q),
                    ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 24),
        _sectionTitle(context, '逐字歌词与动效交互'),
        GlassSurface(
          borderRadius: BorderRadius.circular(FlowTheme.radiusPanel),
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('优先匹配 AMLL TTML 校对逐字歌词'),
                subtitle: const Text('自动查询人工校对逐字时间轴并融合翻译'),
                activeThumbColor: FlowTheme.accent,
                value: settings.preferAmllTtml,
                onChanged: notifier.setPreferAmllTtml,
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('显示歌词翻译'),
                activeThumbColor: FlowTheme.accent,
                value: settings.showTranslation,
                onChanged: notifier.setShowTranslation,
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('显示日语罗马音注音'),
                activeThumbColor: FlowTheme.accent,
                value: settings.showRomanization,
                onChanged: notifier.setShowRomanization,
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('移动端横屏自动开启 3D 封面流（Cover Flow）'),
                subtitle: const Text('横过手机时在音乐库与歌单页呈现带倒影的专辑封面流'),
                activeThumbColor: FlowTheme.accent,
                value: settings.autoLandscapeCoverFlow,
                onChanged: notifier.setAutoLandscapeCoverFlow,
              ),
            ],
          ),
        ),

        const SizedBox(height: 24),
        _sectionTitle(context, '外观主题'),
        GlassSurface(
          borderRadius: BorderRadius.circular(FlowTheme.radiusPanel),
          padding: const EdgeInsets.all(16),
          child: SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(
                value: ThemeMode.dark,
                icon: Icon(Icons.dark_mode_rounded, size: 18),
                label: Text('深色'),
              ),
              ButtonSegment(
                value: ThemeMode.light,
                icon: Icon(Icons.light_mode_rounded, size: 18),
                label: Text('浅色'),
              ),
              ButtonSegment(
                value: ThemeMode.system,
                icon: Icon(Icons.brightness_auto_rounded, size: 18),
                label: Text('跟随系统'),
              ),
            ],
            selected: {settings.themeMode},
            onSelectionChanged: (s) => notifier.setThemeMode(s.first),
          ),
        ),

        const SizedBox(height: 24),
        Center(
          child: Text(
            '流光音乐 · FlowMusic v1.0.0  (Android · Windows · macOS)',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }

  Widget _sectionTitle(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 10),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
