import 'dart:typed_data';
import 'package:drift/drift.dart';

QueryExecutor memoryExecutor() => throw UnimplementedError();
Future<Uint8List> portableDatabase(
        Uint8List? source, Future<void> Function(QueryExecutor) use) =>
    throw UnimplementedError();
