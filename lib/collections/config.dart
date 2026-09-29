import 'package:isar_community/isar.dart';

part 'config.g.dart';

@collection
class Config {
  Id id = Isar.autoIncrement;

  late String configKey;
  late String configValue;
}
