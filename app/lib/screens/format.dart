import 'package:intl/intl.dart';

String shortTime(DateTime t) {
  final now = DateTime.now();
  if (t.year == now.year && t.month == now.month && t.day == now.day) return DateFormat.Hm().format(t);
  if (now.difference(t).inDays < 7) return DateFormat.E().format(t);
  return DateFormat.yMd().format(t);
}
