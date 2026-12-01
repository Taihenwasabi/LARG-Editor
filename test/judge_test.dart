import 'package:flutter_test/flutter_test.dart';
import 'package:larg_editor/engine/judge.dart';
import 'package:larg_editor/engine/model/check.dart';
import 'package:larg_editor/page/editor/editor_models.dart';
import 'package:larg_editor/service/web_export.dart';

Check _check({
  String type = 'text_answer',
  String verify = 'local',
  Map<String, dynamic> params = const {},
}) {
  return Check(
    id: 'c1',
    type: type,
    verify: verify,
    params: Map<String, dynamic>.from(params),
  );
}

void main() {
  group('text_answer', () {
    test('大小写与首尾空白不敏感', () {
      final check = _check(params: {'answer': 'Star'});
      expect(
        LocalJudge.evaluate(check, input: const JudgeInput(text: '  star ')).passed,
        isTrue,
      );
      expect(
        LocalJudge.evaluate(check, input: const JudgeInput(text: 'STAR')).passed,
        isTrue,
      );
    });

    test('答错时用作者填的失败文案', () {
      final check = _check(params: {'answer': 'A', 'fail_text': '再读一遍'});
      final r = LocalJudge.evaluate(check, input: const JudgeInput(text: 'B'));
      expect(r.passed, isFalse);
      expect(r.reason, '再读一遍');
    });

    test('没设标准答案算包错误，不自动放行', () {
      final check = _check(params: {});
      final r = LocalJudge.evaluate(check, input: const JudgeInput(text: '随便'));
      expect(r.passed, isFalse);
      expect(r.reason, contains('没有设置标准答案'));
    });

    test('need_text=true 时空答案不通过', () {
      final check = _check(params: {'answer': 'A', 'need_text': true});
      expect(
        LocalJudge.evaluate(check, input: const JudgeInput(text: '   ')).passed,
        isFalse,
      );
    });
  });

  group('素材数量规则', () {
    test('submit_need 优先于 requireCount', () {
      final c = _check(
        type: 'photo_submit',
        params: {'submit_need': 2, 'requireCount': 5},
      );
      expect(LocalJudge.requiredMedia(c), 2);
    });

    test('requireCount 为 0 或缺省时按 1 个', () {
      expect(LocalJudge.requiredMedia(_check(type: 'photo_submit')), 1);
      expect(
        LocalJudge.requiredMedia(
          _check(type: 'photo_submit', params: {'requireCount': 0}),
        ),
        1,
      );
    });

    test('submit_need 显式 0 表示不需要素材', () {
      expect(
        LocalJudge.requiredMedia(
          _check(type: 'photo_submit', params: {'submit_need': 0}),
        ),
        0,
      );
    });

    test('photo_submit 只认图片', () {
      final c = _check(type: 'photo_submit', params: {'submit_need': 1});
      expect(
        LocalJudge.evaluate(
          c,
          input: const JudgeInput(mediaKinds: ['audio']),
        ).passed,
        isFalse,
      );
      expect(
        LocalJudge.evaluate(
          c,
          input: const JudgeInput(mediaKinds: ['image']),
        ).passed,
        isTrue,
      );
    });

    test('media_submit 认图片音频视频', () {
      final c = _check(type: 'media_submit', params: {'submit_need': 2});
      expect(
        LocalJudge.evaluate(
          c,
          input: const JudgeInput(mediaKinds: ['image', 'video']),
        ).passed,
        isTrue,
      );
    });
  });

  group('AI 与未知类型', () {
    test('有要点时本地判定返回不支持，绝不判通过', () {
      final c = _check(params: {'ai_points': ['讲到湖']});
      final r = LocalJudge.evaluate(c, input: const JudgeInput(text: '湖'));
      expect(r.verdict, JudgeVerdict.unsupported);
      expect(r.passed, isFalse);
    });

    test('旧写法 ai_criteria 同样触发 AI', () {
      final c = _check(params: {'ai_criteria': '提到湖就算对'});
      expect(LocalJudge.requiresAi(c), isTrue);
    });

    test('未知校验类型不通过', () {
      final r = LocalJudge.evaluate(
        _check(type: 'mystery'),
        input: const JudgeInput(),
      );
      expect(r.passed, isFalse);
    });

    test('condition 由剧情条件决定，不走本地判定', () {
      final r = LocalJudge.evaluate(
        _check(type: 'condition'),
        input: const JudgeInput(),
      );
      expect(r.verdict, JudgeVerdict.unsupported);
    });
  });

  group('导出网页与引擎同源', () {
    test('导出的 HTML 注入同一份规则常量', () {
      final pack = EditablePack.empty();
      final html = buildStandaloneHtml(pack);
      expect(
        html,
        contains('"ignoreCase":${JudgeRules.textAnswerIgnoreCase}'),
      );
      expect(
        html,
        contains('"defaultMedia":${JudgeRules.defaultRequiredMedia}'),
      );
    });

    test('导出的 HTML 不再把 AI 检查直接放行', () {
      final pack = EditablePack.empty();
      final check = EditableCheck(
        fileName: 'c1.json',
        type: 'text_answer',
        verify: 'ai',
        params: {
          'ai_points': ['讲到湖'],
        },
      );
      pack.checks.add(check);
      final html = buildStandaloneHtml(pack);
      expect(html, contains('LABELS.aiUnsupported'));
      expect(html, isNot(contains('finishCheck(cp);}\n        else')));
    });
  });
}

