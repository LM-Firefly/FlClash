import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';

/// What a [ConnectedButton] above a table shows: [label], after its [count]
/// where it has one.
class ConnectedButtonLabel extends StatelessWidget {
  const ConnectedButtonLabel({
    super.key,
    required this.label,
    this.count,
    required this.height,
    required this.foreground,
  });

  final String label;
  final Widget? count;
  final double height;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            if (count case final count?)
              DefaultTextStyle.merge(
                style: TextStyle(color: foreground),
                child: count,
              ),
            Text(
              label,
              maxLines: 1,
              style: AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .copyWith(color: foreground),
            ),
          ],
        ),
      ),
    );
  }
}

/// The count of a [ConnectedButtonLabel], in the color the button gives it.
class ConnectedButtonCount extends StatelessWidget {
  const ConnectedButtonCount(this.count, {super.key});

  final String count;

  @override
  Widget build(BuildContext context) {
    return Text(
      count,
      maxLines: 1,
      style: AppTextStyle.subheadline
          .of(context, emphasized: true)
          .toTabular
          .copyWith(color: DefaultTextStyle.of(context).style.color),
    );
  }
}
