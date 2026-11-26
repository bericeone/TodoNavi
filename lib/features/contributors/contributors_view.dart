import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/contributors.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';
import '../workspace/windows_resource_dialog.dart';

class ContributorsView extends StatelessWidget {
  const ContributorsView({super.key});

  static List<(String, String)> get _links => <(String, String)>[
    (tr('Email', '邮箱'), 'mailto:hussamalkhatib24@gmail.com'),
    (tr('Portfolio', '个人主页'), 'https://2hik4.github.io/'),
    (
      tr('LinkedIn', '领英 (LinkedIn)'),
      'https://www.linkedin.com/in/hussam-alkhatib-dev',
    ),
  ];

  Future<void> _open(BuildContext context, String target) async {
    try {
      await const WindowsResourceDialog().open(target);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(failureMessage(error, 'Could not open link.', '无法打开链接。')),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FutureBuilder<String>(
      future: rootBundle.loadString('assets/contributors.json'),
      builder: (context, snapshot) {
        ContributorRegistry? registry;
        String? error;
        if (snapshot.hasData) {
          try {
            registry = ContributorRegistry.parse(snapshot.data!);
          } catch (failure) {
            error = failureMessage(
              failure,
              'Contributor list unavailable.',
              '无法加载贡献者列表。',
            );
          }
        } else if (snapshot.hasError) {
          error = failureMessage(
            snapshot.error!,
            'Contributor list unavailable.',
            '无法加载贡献者列表。',
          );
        }
        return ListView(
          padding: const EdgeInsets.all(28),
          children: [
            Text(
              tr('Contributors', '社区贡献'),
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 22),
            Text(
              tr('Creator', '创建者'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hussam Alkhatib',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      tr('Creator & Project Founder', '创建者与项目发起人'),
                      style: TextStyle(color: scheme.primary),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      tr(
                        'Original concept, product direction, and development of Todorbit.',
                        'Todorbit 的最初构想、产品方向与核心开发。',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final (label, target) in _links)
                          TextButton(
                            onPressed: () => _open(context, target),
                            child: Text(label),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              tr('Community Contributors', '社区贡献者'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            if (error != null) Text(error),
            if (registry == null && error == null)
              const LinearProgressIndicator(),
            if (registry != null && registry.community.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    tr(
                      'Community contributions will appear here after review.',
                      '社区贡献将在审核通过后显示在此处。',
                    ),
                  ),
                ),
              ),
            if (registry != null)
              for (final contribution in registry.community)
                Card(
                  child: ListTile(
                    title: Text(contribution.title),
                    subtitle: Text(
                      '${contribution.name} · ${_contributionTypeLabel(contribution.type.name)}\n${contribution.description}',
                    ),
                    isThreeLine: true,
                    onTap: contribution.profile == null
                        ? null
                        : () => _open(context, contribution.profile.toString()),
                  ),
                ),
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text(tr('How to contribute', '如何参与贡献')),
                  content: Text(
                    tr(
                      'See CONTRIBUTING.md in the Todorbit source repository for pull request and contributor registry instructions.',
                      '请参阅 Todorbit 源码仓库中的 CONTRIBUTING.md，了解提交 Pull Request 与登记贡献者信息的说明。',
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(tr('Close', '关闭')),
                    ),
                  ],
                ),
              ),
              icon: const Icon(Icons.info_outline),
              label: Text(tr('How to contribute', '如何参与贡献')),
            ),
          ],
        );
      },
    );
  }
}

String _contributionTypeLabel(String name) => switch (name) {
  'code' => tr('code', '代码'),
  'feature' => tr('feature', '功能'),
  'bugfix' || 'fix' => tr(name, '问题修复'),
  'design' || 'ui' => tr(name, '设计'),
  'docs' || 'documentation' => tr(name, '文档'),
  'translation' || 'l10n' || 'i18n' => tr(name, '翻译 / 本地化'),
  'testing' || 'test' || 'qa' => tr(name, '测试'),
  'feedback' || 'idea' => tr(name, '反馈与建议'),
  'community' => tr('community', '社区'),
  'other' => tr('other', '其他'),
  _ => name,
};
