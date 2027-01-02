import 'dart:typed_data';

import 'package:cashew_selfhosted/struct/ledgerBackup.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';

/// Signs an invented person in, without any server.
void demoSession({bool admin = true, int people = 3}) {
  selfHostedSession = SelfHostedSession(
    serverUrl: 'https://home.example',
    email: 'anna@example.test',
    sessionToken: 'token',
    expiresAt: DateTime(2100),
  );
  cachedServerProfile = ServerProfile(
    id: 1,
    email: 'anna@example.test',
    name: 'Анна',
    isAdmin: admin,
    datasetId: 1,
    householdSize: people,
  );
}

final demoPeople = [
  ServerUser(
      id: 1,
      email: 'anna@example.test',
      name: 'Анна',
      isAdmin: true,
      datasetId: 1),
  ServerUser(
      id: 2,
      email: 'igor@example.test',
      name: 'Игорь',
      isAdmin: false,
      datasetId: 1),
  ServerUser(
      id: 3,
      email: 'vera@example.test',
      name: 'Вера',
      isAdmin: false,
      datasetId: 2),
];

class DemoBackups extends LedgerBackups {
  final files = [
    SyncFile(
        name: 'cashew-v49-auto-2027-01-18.sqlite',
        modifiedTime: DateTime(2027, 1, 18, 3)),
    SyncFile(
        name: 'cashew-v49-safety-2027-01-17.sqlite',
        modifiedTime: DateTime(2027, 1, 17, 20, 15)),
  ];

  @override
  void guard() {}

  @override
  late final BackupTransport server = _Transport(files);
}

class _Transport implements BackupTransport {
  _Transport(this.files);

  final List<SyncFile> files;

  @override
  Future<List<SyncFile>> listFiles() async => [...files];

  @override
  Future<Uint8List> getFile(String id) async => Uint8List(0);

  @override
  Future<void> deleteFile(String id) async =>
      files.removeWhere((f) => f.id == id);

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
