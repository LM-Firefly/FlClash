import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

class InfoSection extends StatelessWidget {
  const InfoSection({
    super.key,
    required this.info,
    this.actions = const [],
    required this.child,
  });

  final Info info;
  final List<IconButtonData> actions;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      InfoHeader(info: info, actions: actions),
      Padding(
        padding: context.listInsets.page(top: infoSectionContentGap),
        child: child,
      ),
    ],
  );
}
