import 'package:cashew_selfhosted/database/tables.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

late FinanceDatabase database;
late SharedPreferences sharedPreferences;
final uuid = Uuid();
