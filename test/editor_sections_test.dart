import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:larg_editor/component/engine.dart';
import 'package:larg_editor/engine/package_io.dart';
import 'package:larg_editor/page/editor/editor_models.dart';
import 'package:larg_editor/service/web_export.dart';

const _routesText = '''{
  "id": "main",
  "name": "主线",
  "nodes": ["s1", "s2"]
}
''';

const _mapText = '''{
  "image": "assets/picture/map.png",
  "width": 1024,
  "height": 768,
  "nodes": [
    { "id": "n1", "label": "启程", "x": 128, "y": 256, "stageId": "s1" }
  ],
  "paths": [
    { "id": "walk", "nodes": ["n1"] }
  ]
}
''';

const _flowText = '''{
  "background": "",
  "nodes": [
    { "id": "f1", "x": 1, "y": 1, "layer": 0, "stageId": "s1", "label": "启程" }
  ]
}
''';

Uint8List _zipWithSections() {
  final archive = Archive();
  void add(String name, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  add('secpack/basicInfo.json', '{"gameName":"节测试","Id":"g-sec-0001"}');
  add(
    'secpack/stage/1.json',
    '{"id":"s1","lines":[{"type":"narration","text":"x","lineId":"l1"}],'
    '"checkpoint":[{"text":"走","next":"s2"}]}',
  );
  add(
    'secpack/stage/2.json',
    '{"id":"s2","lines":[{"type":"narration","text":"y","lineId":"l1"}],'
    '"checkpoint":[]}',
  );
  add('secpack/routes/main.json', _routesText);
  add('secpack/map/map.json', _mapText);
  add('secpack/flow/flow.json', _flowText);
  final encoded = ZipEncoder().encode(archive)!;
  return encoded is Uint8List ? encoded : Uint8List.fromList(encoded);
}

EditablePack _imported() => EditablePack.fromZip(_zipWithSections(), root: 'secpack');

void main() {
  test('导入时 routes/map/flow 作为包内节原样读入', () {
    final pack = _imported();
    expect(
      pack.sections.keys,
      containsAll(['routes/main.json', 'map/map.json', 'flow/flow.json']),
    );
    expect(pack.sections['routes/main.json'], _routesText);
    expect(pack.sections['map/map.json'], _mapText);
    expect(pack.sections['flow/flow.json'], _flowText);
    expect(pack.importedMedia.keys, isNot(contains('map/map.json')));
    expect(pack.mediaPaths, isNot(contains('flow/flow.json')));
  });

  test('导出再导入，三个节逐字一致', () {
    final pack = _imported();
    final out = packToZipBytes(pack.toArchiveEntries(), rootName: pack.name);
    final files = unpackZipBytes(out);
    expect(utf8.decode(files['routes/main.json']!), _routesText);
    expect(utf8.decode(files['map/map.json']!), _mapText);
    expect(utf8.decode(files['flow/flow.json']!), _flowText);

    final again = EditablePack.fromZip(out, root: 'secpack');
    expect(again.sections['routes/main.json'], _routesText);
    expect(again.sections['map/map.json'], _mapText);
    expect(again.sections['flow/flow.json'], _flowText);
  });

  test('导出的包能被引擎读出三个节', () {
    final pack = _imported();
    final out = packToZipBytes(pack.toArchiveEntries(), rootName: pack.name);
    final files = unpackZipBytes(out);
    final engine = GameEngine(tokenProvider: InMemoryTokenProvider('e2e'))
      ..useSource(MemoryPackageSource(root: 'memory', files: {'secpack': files}));
    final loaded = engine.load(engine.listPackages().single);
    expect(loaded.routes.keys, contains('main'));
    expect(loaded.map.image, 'assets/picture/map.png');
    expect(loaded.map.nodes.single.id, 'n1');
    expect(loaded.map.nodes.single.x, 128);
    expect(loaded.flow.nodes.single.x, 1);
  });

  test('网页版导出的 payload 里带三个节，且不混进 media', () {
    final pack = _imported();
    final html = buildStandaloneHtml(pack);
    const marker = '<script type="application/json" id="pack">';
    final start = html.indexOf(marker);
    expect(start, greaterThan(-1));
    final end = html.indexOf('</script>', start);
    final payload =
        jsonDecode(html.substring(start + marker.length, end))
            as Map<String, dynamic>;
    final files = payload['files'] as Map<String, dynamic>;
    expect(files['routes/main.json'], _routesText);
    expect(files['map/map.json'], _mapText);
    expect(files['flow/flow.json'], _flowText);
    final media = payload['media'] as Map<String, dynamic>;
    expect(media.containsKey('map/map.json'), isFalse);
    expect(media.containsKey('flow/flow.json'), isFalse);
  });

  test('toFiles 直接带出三个节', () {
    final pack = _imported();
    final files = pack.toFiles();
    expect(files['routes/main.json'], _routesText);
    expect(files['map/map.json'], _mapText);
    expect(files['flow/flow.json'], _flowText);
  });

  test('草稿往返保留三个节', () {
    final pack = _imported();
    final back = EditablePack.fromDraftJson(pack.toDraftJson());
    expect(back.sections['routes/main.json'], _routesText);
    expect(back.sections['map/map.json'], _mapText);
    expect(back.sections['flow/flow.json'], _flowText);
  });
}
