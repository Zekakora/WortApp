import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wortapp/algorithms/sm2_algorithm.dart';
import 'package:wortapp/data/database/app_database.dart';
import 'package:wortapp/providers/study_provider.dart';

/// 每词「连续答对 X 次才算学会」
///
/// 规则（2026-12 调整后的语义）：
/// - 首次作答选「熟悉 / 简单」→ 直接过关，不会被排回队列；
/// - 只有答错（忘记 / 模糊）的词进入补考，补考阶段要求连续答对 goal 次；
/// - 补考中答错则清零重新计数。
void main() {
  late AppDatabase db;
  late StudySessionNotifier notifier;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.deckDao.createDeck(
      DecksCompanion.insert(
        name: '测试词书',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
    notifier = StudySessionNotifier(db);
  });

  tearDown(() async {
    await db.close();
  });

  Future<int> addWord(String german) => db.wordDao.createWord(
    WordsCompanion.insert(
      deckId: 1,
      german: german,
      chinese: '释义',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ),
  );

  Future<void> start({int goal = 1}) => notifier.startSession(
    deckId: 1,
    dailyNewLimit: 20,
    dailyReviewLimit: 50,
    roundLimit: 10,
    consecutiveGoal: goal,
  );

  test('goal=1 时保持原有行为：答对一次即通过', () async {
    await addWord('wort1');
    await start();
    expect(notifier.state.consecutiveGoal, 1);

    await notifier.submitFeedback(FeedbackLevel.good);
    final s = notifier.state;
    expect(s.redoQueue, isEmpty);
    expect(s.isCompleted, isTrue);
  });

  test('首次作答选「熟悉」直接过关：即使 goal=3 也不排回队列', () async {
    await addWord('wort1');
    await start(goal: 3);

    await notifier.submitFeedback(FeedbackLevel.good);
    final s = notifier.state;
    expect(s.redoQueue, isEmpty, reason: '熟悉的词不再额外复习');
    expect(s.isCompleted, isTrue);
    expect(s.progressTitle, '1/1');
  });

  test('答错的词在补考阶段要连续答对 goal 次才过关', () async {
    final id = await addWord('wort1');
    await start(goal: 2);

    // 首次答错 → 进入补考
    await notifier.submitFeedback(FeedbackLevel.forgot);
    var s = notifier.state;
    expect(s.redoQueue, [id]);
    expect(s.isCompleted, isFalse);
    expect(s.progressTitle, isNot(contains('重考')));

    // 补考第 1 次答对：连续次数 1/2，仍排回队列
    await notifier.submitFeedback(FeedbackLevel.good);
    s = notifier.state;
    expect(s.sessionStreak[id], 1);
    expect(s.redoQueue, [id]);
    expect(s.isCompleted, isFalse);

    // 补考第 2 次答对：2/2，过关
    await notifier.submitFeedback(FeedbackLevel.good);
    s = notifier.state;
    expect(s.sessionStreak[id], 2);
    expect(s.redoQueue, isEmpty);
    expect(s.isCompleted, isTrue);
  });

  test('补考中答错会清零连续次数', () async {
    final id = await addWord('wort1');
    await start(goal: 2);

    await notifier.submitFeedback(FeedbackLevel.forgot); // 进入补考
    await notifier.submitFeedback(FeedbackLevel.good); // 1/2
    expect(notifier.state.sessionStreak[id], 1);

    await notifier.submitFeedback(FeedbackLevel.forgot); // 清零
    expect(notifier.state.sessionStreak[id], 0);
    expect(notifier.state.isCompleted, isFalse);

    await notifier.submitFeedback(FeedbackLevel.good); // 1/2
    expect(notifier.state.sessionStreak[id], 1);
    expect(notifier.state.isCompleted, isFalse);

    await notifier.submitFeedback(FeedbackLevel.good); // 2/2
    expect(notifier.state.sessionStreak[id], 2);
    expect(notifier.state.isCompleted, isTrue);
  });

  test('多个错词各自独立计数，全部过关才结束', () async {
    final first = await addWord('wort1');
    final second = await addWord('wort2');
    await start(goal: 2);

    // 两个都答错 → 都进补考
    await notifier.submitFeedback(FeedbackLevel.forgot);
    await notifier.submitFeedback(FeedbackLevel.forgot);
    var s = notifier.state;
    expect(s.redoQueue, [first, second]);

    // 第一个补考答对（1/2）→ 排到队尾
    await notifier.submitFeedback(FeedbackLevel.good);
    s = notifier.state;
    expect(s.sessionStreak[first], 1);
    expect(s.redoQueue, [second, first]);

    // 第二个补考答对（1/2）→ 也回队列
    await notifier.submitFeedback(FeedbackLevel.good);
    s = notifier.state;
    expect(s.sessionStreak[second], 1);

    // 再各答对一次，逐个过关
    await notifier.submitFeedback(FeedbackLevel.good);
    await notifier.submitFeedback(FeedbackLevel.good);
    s = notifier.state;
    expect(s.sessionStreak[first], 2);
    expect(s.sessionStreak[second], 2);
    expect(s.redoQueue, isEmpty);
    expect(s.isCompleted, isTrue);
  });
}
