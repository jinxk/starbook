import 'package:flutter/services.dart';

import '../../domain/repositories.dart';

/// A folder picked with Android's folder picker, read and written through
/// MainActivity.
class ChannelFolder implements SharedFolder {
  static const _channel = MethodChannel('starbook/folder');

  @override
  Future<({String uri, String name})?> pick() async {
    final picked = await _channel.invokeMapMethod<String, String>('pick');
    if (picked == null) return null;
    return (uri: picked['uri']!, name: picked['name']!);
  }

  @override
  Future<List<FolderFile>> list(String uri) async => [
    for (final f in (await _channel.invokeListMethod<Map<Object?, Object?>>(
      'list',
      {'uri': uri},
    ))!)
      (name: f['name']! as String, modified: f['modified']! as int),
  ];

  @override
  Future<Uint8List> read(String uri, String name) async => (await _channel
      .invokeMethod<Uint8List>('read', {'uri': uri, 'name': name}))!;

  @override
  Future<void> write(String uri, String name, Uint8List bytes) => _channel
      .invokeMethod<void>('write', {'uri': uri, 'name': name, 'bytes': bytes});

  @override
  Future<void> delete(String uri, String name) =>
      _channel.invokeMethod<void>('delete', {'uri': uri, 'name': name});

  @override
  Future<void> forget(String uri) =>
      _channel.invokeMethod<void>('forget', {'uri': uri});
}
