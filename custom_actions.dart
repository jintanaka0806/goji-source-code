// Automatic FlutterFlow imports
import '/backend/backend.dart';
import '/flutter_flow/ff_builtin_enums.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/custom_code/actions/index.dart'; // Imports other custom actions
import '/flutter_flow/custom_functions.dart'; // Imports custom functions
import 'package:flutter/material.dart' hide RepeatMode;
// Begin custom action code
// DO NOT REMOVE OR MODIFY THE CODE ABOVE!

import 'package:cloud_firestore/cloud_firestore.dart';

Future<List<DocumentReference>> recomendfriend(
  String? currentUserUid,
) async {
  if (currentUserUid == null || currentUserUid.isEmpty) {
    return [];
  }

  final firestore = FirebaseFirestore.instance;

  // 自分のusersドキュメントを取得
  final myQuery = await firestore
      .collection('users')
      .where('uid', isEqualTo: currentUserUid)
      .limit(1)
      .get();

  if (myQuery.docs.isEmpty) {
    return [];
  }

  final myData = myQuery.docs.first.data();

  // friends = [自分のUID, 友達A, 友達B...]
  final myFriends = List<String>.from(
    myData['friends'] ?? [],
  );

  // 自分自身を除外
  myFriends.remove(currentUserUid);

  if (myFriends.isEmpty) {
    return [];
  }

  // おすすめUID
  final recommendations = <String>{};

  // 友達の友達を探す
  for (final friendUid in myFriends) {
    final friendQuery = await firestore
        .collection('users')
        .where('uid', isEqualTo: friendUid)
        .limit(1)
        .get();

    if (friendQuery.docs.isEmpty) {
      continue;
    }

    final friendData = friendQuery.docs.first.data();

    final friendFriends = List<String>.from(
      friendData['friends'] ?? [],
    );

    recommendations.addAll(friendFriends);
  }

  // 自分自身を除外
  recommendations.remove(currentUserUid);

  // すでに友達の人を除外
  recommendations.removeAll(myFriends);

  // UID → usersドキュメントのReferenceに変換
  final result = <DocumentReference>[];

  for (final uid in recommendations) {
    final userQuery = await firestore
        .collection('users')
        .where('uid', isEqualTo: uid)
        .limit(1)
        .get();

    if (userQuery.docs.isNotEmpty) {
      result.add(userQuery.docs.first.reference);
    }
  }

  return result;
}

// Set your action name, define your arguments and return parameter,
// and then add the boilerplate code using the `</>` button on the right!


// Automatic FlutterFlow imports
import '/backend/backend.dart';
import '/flutter_flow/ff_builtin_enums.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/custom_code/actions/index.dart'; // Imports other custom actions
import '/flutter_flow/custom_functions.dart'; // Imports custom functions
import 'package:flutter/material.dart' hide RepeatMode;
// Begin custom action code
// DO NOT REMOVE OR MODIFY THE CODE ABOVE!

import '/custom_code/actions/index.dart';
import '/flutter_flow/custom_functions.dart';

Future<String> createTerritoryGameIfNeeded(
  String chatId,
  String player1Id,
  String player2Id,
) async {
  final firestore = FirebaseFirestore.instance;
  final gamesRef = firestore.collection('territoryGames');
  final usersRef = firestore.collection('users');

  // 毎日17:00を境目にサイクルを判定
  final now = DateTime.now();
  final cycleDate = now.subtract(const Duration(hours: 17));

  final currentCycle = '${cycleDate.year.toString().padLeft(4, '0')}-'
      '${cycleDate.month.toString().padLeft(2, '0')}-'
      '${cycleDate.day.toString().padLeft(2, '0')}';

  final ids = [player1Id, player2Id]..sort();

  // 現在の対戦ゲームを取得
  final existingGames = await gamesRef
      .where('chatId', isEqualTo: chatId)
      .where('status', isEqualTo: 'active')
      .limit(1)
      .get();

  // ゲームがまだない場合は新規作成
  if (existingGames.docs.isEmpty) {
    final newGame = await gamesRef.add({
      'chatId': chatId,
      'player1Id': ids[0],
      'player2Id': ids[1],
      'cycle': currentCycle,
      'status': 'active',
      'claimedBingoLines': <String>[],
      'cells': List<int>.filled(25, 0),
    });

    return newGame.id;
  }

  final gameDoc = existingGames.docs.first;
  final gameRef = gameDoc.reference;

  // 同じサイクルなら何もしない
  if (gameDoc.data()['cycle'] == currentCycle) {
    return gameDoc.id;
  }

  // ユーザー情報を取得
  final p1Query = await usersRef.where('uid', isEqualTo: ids[0]).limit(1).get();

  final p2Query = await usersRef.where('uid', isEqualTo: ids[1]).limit(1).get();

  if (p1Query.docs.isEmpty || p2Query.docs.isEmpty) {
    throw Exception('プレイヤーのユーザー情報が見つかりません。');
  }

  final p1Ref = p1Query.docs.first.reference;
  final p2Ref = p2Query.docs.first.reference;

  // 勝敗・ビンゴ・ポイント・リセット
  return await firestore.runTransaction<String>((transaction) async {
    final latestGame = await transaction.get(gameRef);

    if (!latestGame.exists) {
      throw Exception('ゲームが見つかりません。');
    }

    final gameData = latestGame.data()!;
    final latestCycle = gameData['cycle'] as String? ?? '';

    // 他の読み込みですでに更新されていたら再加算しない
    if (latestCycle == currentCycle) {
      return gameDoc.id;
    }

    // 盤面を取得
    final cells = List<int>.from(
      gameData['cells'] ?? List<int>.filled(25, 0),
    );

    if (cells.length != 25) {
      throw Exception('cellsの数が25個ではありません。');
    }

    // ユーザー情報を取得
    final p1Snapshot = await transaction.get(p1Ref);
    final p2Snapshot = await transaction.get(p2Ref);

    if (!p1Snapshot.exists || !p2Snapshot.exists) {
      throw Exception('プレイヤーのユーザー情報が見つかりません。');
    }

    // 所有マス数を集計
    final p1Count = cells.where((owner) => owner == 1).length;
    final p2Count = cells.where((owner) => owner == 2).length;

    // 横5列・縦5列・斜め2列
    final lines = <List<int>>[];

    for (int row = 0; row < 5; row++) {
      lines.add(List.generate(5, (col) => row * 5 + col));
    }

    for (int col = 0; col < 5; col++) {
      lines.add(List.generate(5, (row) => row * 5 + col));
    }

    lines.add(List.generate(5, (i) => i * 6));
    lines.add(List.generate(5, (i) => i * 4 + 4));

    int p1BingoCount = 0;
    int p2BingoCount = 0;

    for (final line in lines) {
      final lineOwners = line.map((index) => cells[index]).toList();

      if (lineOwners.every((owner) => owner == 1)) {
        p1BingoCount++;
      }

      if (lineOwners.every((owner) => owner == 2)) {
        p2BingoCount++;
      }
    }

    // ビンゴ1列50ポイント、勝利300ポイント
    int p1Reward = p1BingoCount * 50;
    int p2Reward = p2BingoCount * 50;

    String result;

    if (p1Count > p2Count) {
      p1Reward += 300;
      result = 'player1_wins';
    } else if (p2Count > p1Count) {
      p2Reward += 300;
      result = 'player2_wins';
    } else {
      result = 'draw';
    }

    // 報酬を加算
    if (p1Reward > 0) {
      transaction.update(p1Ref, {
        'points': FieldValue.increment(p1Reward),
      });
    }

    if (p2Reward > 0) {
      transaction.update(p2Ref, {
        'points': FieldValue.increment(p2Reward),
      });
    }

    // 25マスをすべて空き状態に戻す
    transaction.update(gameRef, {
      'cells': List<int>.filled(25, 0),
      'cycle': currentCycle,
      'claimedBingoLines': <String>[],
      'lastWinnerId':
          p1Count == p2Count ? '' : (p1Count > p2Count ? ids[0] : ids[1]),
      'lastPlayer1Count': p1Count,
      'lastPlayer2Count': p2Count,
      'lastPlayer1BingoCount': p1BingoCount,
      'lastPlayer2BingoCount': p2BingoCount,
      'lastPlayer1Reward': p1Reward,
      'lastPlayer2Reward': p2Reward,
      'lastResult': result,
    });

    return gameDoc.id;
  });
}

// Set your action name, define your arguments and return parameter,
// and then add the boilerplate code using the </> button on the right!

// Set your action name, define your arguments and return parameter,
// and then add the boilerplate code using the `</>` button on the right!


// Automatic FlutterFlow imports
import '/backend/backend.dart';
import '/flutter_flow/ff_builtin_enums.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/custom_code/actions/index.dart'; // Imports other custom actions
import '/flutter_flow/custom_functions.dart'; // Imports custom functions
import 'package:flutter/material.dart' hide RepeatMode;
// Begin custom action code
// DO NOT REMOVE OR MODIFY THE CODE ABOVE!

Future<String> drawMysteryEvent(
  String myUid,
  String cycle,
) async {
  try {
    final db = FirebaseFirestore.instance;

    // =====================================
    // ① ランダム選択
    // =====================================

    int randomIndex(int max, String salt) {
      if (max <= 0) return 0;

      final randomId = db.collection('_random').doc().id;

      final value = randomId.codeUnits.fold<int>(
        DateTime.now().microsecondsSinceEpoch & 0x7fffffff,
        (current, unit) => (current * 31 + unit) & 0x7fffffff,
      );

      return (value ^ salt.hashCode).abs() % max;
    }

    // =====================================
    // ② 自分のユーザー情報を取得
    // =====================================

    final myQuery = await db
        .collection('users')
        .where('uid', isEqualTo: myUid)
        .limit(1)
        .get();

    if (myQuery.docs.isEmpty) {
      return 'ユーザー情報が見つかりませんでした。';
    }

    final myRef = myQuery.docs.first.reference;
    final myData = myQuery.docs.first.data();

    final myPoints = (myData['points'] as num?)?.toInt() ?? 0;

    final myName = myData['display_name']?.toString().trim().isNotEmpty == true
        ? myData['display_name'].toString()
        : '自分';

    if (myPoints < 300) {
      return 'ポイントが足りません！300ポイント必要です。';
    }

    // =====================================
    // ③ 友達リスト
    // =====================================

    final friends = (myData['friends'] as List<dynamic>? ?? [])
        .whereType<String>()
        .where((uid) => uid != myUid)
        .toList();

    // =====================================
    // ④ イベント抽選
    // =====================================
    //
    // 0～39  : 自分のポイント 40%
    // 40～71 : 友達のポイント 32%
    // 72～75 : 全ポイント交換 4%
    // 76～79 : テリトリー操作 4%
    // 80～99 : メッセージ 20%
    //

    final roll = randomIndex(100, 'category');

    String event;

    if (roll < 40) {
      final selfEvents = [
        'selfPlus1000',
        'selfMinus1000',
        'selfPlus600',
        'selfMinus500',
      ];

      event = selfEvents[randomIndex(4, 'selfEvent')];
    } else if (roll < 72) {
      if (friends.isEmpty) {
        return '友達がいないため、このイベントは実行できません。ポイントは消費されていません。';
      }

      final friendEvents = [
        'friendPlus500',
        'friendPlus1000',
        'friendMinus1000',
        'friendMinus300',
      ];

      event = friendEvents[randomIndex(4, 'friendEvent')];
    } else if (roll < 73) {
      if (friends.isEmpty) {
        return '友達がいないため、このイベントは実行できません。ポイントは消費されていません。';
      }

      event = 'friendExchange';
    } else if (roll < 80) {
      if (friends.isEmpty) {
        return '友達がいないため、このイベントは実行できません。ポイントは消費されていません。';
      }

      event = 'territoryRandomize';
    } else {
      if (friends.isEmpty) {
        return '友達がいないため、このイベントは実行できません。ポイントは消費されていません。';
      }

      event = 'sendMessage';
    }

    // =====================================
    // ⑤ ランダムな友達を選択
    // =====================================

    String? friendUid;
    String? friendName;

    DocumentReference<Map<String, dynamic>>? friendRef;
    DocumentReference<Map<String, dynamic>>? chatRef;
    DocumentReference<Map<String, dynamic>>? territoryRef;

    String? selectedChatId;
    String? messageText;

    final isFriendEvent = event.startsWith('friend') ||
        event == 'sendMessage' ||
        event == 'territoryRandomize';

    if (isFriendEvent) {
      friendUid = friends[randomIndex(friends.length, 'friend')];

      final friendQuery = await db
          .collection('users')
          .where('uid', isEqualTo: friendUid)
          .limit(1)
          .get();

      if (friendQuery.docs.isEmpty) {
        return '友達の情報が見つかりませんでした。ポイントは消費されていません。';
      }

      friendRef = friendQuery.docs.first.reference;

      friendName = friendQuery.docs.first.data()['display_name']?.toString();

      if (friendName == null || friendName.trim().isEmpty) {
        friendName = '友達';
      }

      // =====================================
      // ⑥ chatIdを作成
      // =====================================

      selectedChatId = myUid.compareTo(friendUid) < 0
          ? '${myUid}_$friendUid'
          : '${friendUid}_$myUid';
    }

    // =====================================
    // ⑦ メッセージイベントの準備
    // =====================================

    if (event == 'sendMessage') {
      final chatQuery = await db
          .collection('chats')
          .where('chatId', isEqualTo: selectedChatId)
          .limit(1)
          .get();

      if (chatQuery.docs.isEmpty) {
        return 'チャットが見つかりませんでした。ポイントは消費されていません。';
      }

      chatRef = chatQuery.docs.first.reference;

      final messages = <String>[
        'そういえば今日ちょっと思ったんだけど',
        'なんか今ふと思い出した',
        'これといって用事はないです',
        '特に意味はないんだけどね',
        'なんとなく送ってみた',
        'ちょっとだけ伝えたいことがあった',
        'そういう日もあるよね',
        'なんかそんな気がした',
        'これは覚えておいてほしい',
        '今日も平和ですね',
        'たぶん大丈夫だと思います',
        'なんかいいことありそう',
        'ところで元気ですか',
        'ちょっと報告があります',
        '報告するほどでもない報告でした',
        '今日の床はいつも通りでした',
        'さっき時計を見たら時間が進んでました',
        '今日も無事に水を飲みました',
        'さっき右足から歩き始めました',
        '今日の空は上にありました',
        '今日はちゃんと今日でした',
        'さっき椅子に座りました',
        '今日も重力が働いています',
        '今のところ地球は丸そうです',
        '今日は昨日の次の日でした',
        '特に事件は起きていません',
        '今日のところは人間やってます',
        'さっき何かを考えていました',
        '何を考えていたかは忘れました',
        '以上、現場からでした',
        '実は前から気になっていました',
        'そろそろ言うべきだと思って',
        'これは秘密なんだけど',
        'ついにこの時が来ました',
        'ずっと考えていたことがあります',
        'やっぱりそういうことだったんだ',
        'もう気づいているかもしれないけど',
        'ここだけの話です',
        'いつか話そうと思っていました',
        'ついに答えが出ました',
        'これ以上は言えません',
        '詳細はまだ秘密です',
        'その件についてですが',
        '今ならまだ間に合います',
        '何の話かは聞かないでください',
        'それはさすがに草',
        'いや、そういうことじゃない',
        'なるほど、完全に理解した',
        'それはまた別のお話',
        'ちょっと待って今考えてる',
        'それについては検討します',
        'いい質問ですね',
        'その発想はなかった',
        'これは大変なことになりました',
        'まさかそう来るとは',
        'それは盲点でした',
        'いったん落ち着きましょう',
        'ここで一つ提案があります',
        'その話、詳しく聞こうか',
        'これは歴史に残る出来事です',
        '今日のラッキーカラーは透明です',
        '今なら空を飛べる気がします',
        '今日は靴下の調子がいい',
        'さっき壁と目が合いました',
        '冷蔵庫に何かある気がする',
        '今日の自分は少し違います',
        'なんとなくカレーの気分です',
        '今日はパンに感謝しています',
        'さっき謎の自信が湧きました',
        '今、何かを忘れている気がする',
        '今日の運勢はたぶん普通です',
        'なんか机が頼もしく見える',
        '今日は早めに寝る予定です（予定）',
        'さっき自分の影を確認しました',
        '今日はなかなかの一日ですね',
        'そうなんだよね',
        'それはある',
        'たしかにね',
        'なんとなくね',
        'まあ、そういうこと',
        'いいと思います',
        'これは重要です',
        '忘れないでください',
        '6767',
        '67',
        'みんな聞いてくんね',
        'みんな耳ふさいでくんね',
        'おっもろ',
        'お遊びはここまでだ',
        '今日はここまで',
      ];

      messageText = messages[randomIndex(messages.length, 'message')];
    }

    // =====================================
    // ⑧ テリトリーゲームを検索
    // =====================================

    if (event == 'territoryRandomize') {
      final territoryQuery = await db
          .collection('territoryGames')
          .where('chatId', isEqualTo: selectedChatId)
          .where('cycle', isEqualTo: cycle)
          .limit(1)
          .get();

      if (territoryQuery.docs.isEmpty) {
        return 'この友達との今のサイクルのテリトリーゲームが見つかりません。ポイントは消費されていません。';
      }

      territoryRef = territoryQuery.docs.first.reference;
    }

    // =====================================
    // ⑨ メッセージ作成用ドキュメント
    // =====================================

    final messageRef = db.collection('messages').doc();

    // =====================================
    // ⑩ Firestoreトランザクション
    // =====================================

    final result = await db.runTransaction<String>(
      (transaction) async {
        // ---------- 必要なデータを先に取得 ----------

        final mySnapshot = await transaction.get(myRef);

        if (!mySnapshot.exists) {
          return '自分のユーザー情報が見つかりません。';
        }

        final currentData = mySnapshot.data() ?? {};

        final currentPoints = (currentData['points'] as num?)?.toInt() ?? 0;

        if (currentPoints < 300) {
          return 'ポイントが足りません！';
        }

        DocumentSnapshot<Map<String, dynamic>>? friendSnapshot;
        DocumentSnapshot<Map<String, dynamic>>? chatSnapshot;
        DocumentSnapshot<Map<String, dynamic>>? territorySnapshot;

        if (friendRef != null) {
          friendSnapshot = await transaction.get(friendRef);

          if (!friendSnapshot.exists) {
            return '友達の情報が見つかりません。';
          }

          final currentFriends =
              (currentData['friends'] as List<dynamic>? ?? [])
                  .whereType<String>()
                  .toList();

          if (!currentFriends.contains(friendUid)) {
            return '友達リストが変更されています。もう一度試してください。';
          }
        }

        if (event == 'sendMessage') {
          chatSnapshot = await transaction.get(chatRef!);

          if (!chatSnapshot.exists) {
            return 'チャットが見つかりません。ポイントは消費されていません。';
          }
        }

        if (event == 'territoryRandomize') {
          territorySnapshot = await transaction.get(territoryRef!);

          if (!territorySnapshot.exists) {
            return 'テリトリーゲームが見つかりません。';
          }
        }

        // =====================================
        // ⑪ ポイント計算
        // =====================================

        int finalMyPoints = currentPoints - 300;
        int? newFriendPoints;

        String resultText = '';

        // =====================================
        // ⑫ 自分のポイントイベント
        // =====================================

        switch (event) {
          case 'selfPlus1000':
            finalMyPoints += 1000;
            resultText = '大当たり！自分のポイントが1000増えた！';
            break;

          case 'selfMinus1000':
            final penalty = finalMyPoints < 1000 ? finalMyPoints : 1000;

            finalMyPoints -= penalty;

            resultText = '残念！自分のポイントが$penalty減った！';
            break;

          case 'selfPlus600':
            finalMyPoints += 600;
            resultText = '当たり！自分のポイントが600増えた！';
            break;

          case 'selfMinus500':
            final penalty = finalMyPoints < 500 ? finalMyPoints : 500;

            finalMyPoints -= penalty;

            resultText = '残念！自分のポイントが$penalty減った！';
            break;
        }

        // =====================================
        // ⑬ 友達のポイントイベント
        // =====================================

        if (event.startsWith('friend')) {
          final friendData = friendSnapshot!.data()!;

          final friendPoints = (friendData['points'] as num?)?.toInt() ?? 0;

          newFriendPoints = friendPoints;

          if (event == 'friendPlus500') {
            newFriendPoints += 500;

            resultText = '$friendNameのポイントが500増えた！';
          } else if (event == 'friendPlus1000') {
            newFriendPoints += 1000;

            resultText = '$friendNameのポイントが1000増えた！';
          } else if (event == 'friendMinus1000') {
            final penalty = friendPoints < 1000 ? friendPoints : 1000;

            newFriendPoints -= penalty;

            resultText = '$friendNameのポイントが$penalty減った！';
          } else if (event == 'friendMinus300') {
            final penalty = friendPoints < 300 ? friendPoints : 300;

            newFriendPoints -= penalty;

            resultText = '$friendNameのポイントが$penalty減った！';
          } else if (event == 'friendExchange') {
            // 抽選料金を引いた後の自分の残高と交換

            final myPointsAfterFee = finalMyPoints;

            finalMyPoints = friendPoints;
            newFriendPoints = myPointsAfterFee;

            resultText = '$friendNameと全ポイントを交換した！\n'
                '自分：$finalMyPointsポイント\n'
                '$friendName：$newFriendPointsポイント';
          }
        }

        // =====================================
        // ⑭ テリトリー操作イベント
        // =====================================

        if (event == 'territoryRandomize') {
          final territoryData = territorySnapshot!.data()!;

          // サイクル確認
          if (territoryData['cycle']?.toString() != cycle) {
            return 'テリトリーのサイクルが違います。ポイントは消費されていません。';
          }

          // ゲーム状態確認
          if (territoryData['status']?.toString() != 'active') {
            return 'このテリトリーゲームは現在プレイできません。ポイントは消費されていません。';
          }

          // プレイヤーID確認
          final player1Id = territoryData['player1Id']?.toString();

          final player2Id = territoryData['player2Id']?.toString();

          if (player1Id == null || player2Id == null) {
            return 'プレイヤー情報が見つかりません。ポイントは消費されていません。';
          }

          if (!((player1Id == myUid && player2Id == friendUid) ||
              (player2Id == myUid && player1Id == friendUid))) {
            return 'テリトリーの参加者が一致しません。ポイントは消費されていません。';
          }

          // cells取得
          final cellsRaw = territoryData['cells'];

          if (cellsRaw is! List || cellsRaw.length != 25) {
            return 'テリトリーのマス情報が正しくありません。ポイントは消費されていません。';
          }

          final updatedCells = <int>[];

          for (final value in cellsRaw) {
            if (value is! num) {
              return 'マス情報に不正な値があります。ポイントは消費されていません。';
            }

            final cellValue = value.toInt();

            if (cellValue != 0 && cellValue != 1 && cellValue != 2) {
              return 'マス情報に不正な値があります。ポイントは消費されていません。';
            }

            updatedCells.add(cellValue);
          }

          // 自分が1か2かを判定
          final myCellValue = player1Id == myUid ? 1 : 2;

          // 空きマスを取得
          final emptyIndices = <int>[];

          for (int i = 0; i < updatedCells.length; i++) {
            if (updatedCells[i] == 0) {
              emptyIndices.add(i);
            }
          }

          if (emptyIndices.isEmpty) {
            return '空いているマスがありません。ポイントは消費されていません。';
          }

          // 空きマスをシャッフル
          for (int i = emptyIndices.length - 1; i > 0; i--) {
            final j = randomIndex(i + 1, 'territoryShuffle$i');

            final temp = emptyIndices[i];
            emptyIndices[i] = emptyIndices[j];
            emptyIndices[j] = temp;
          }

          // 5～10マスをランダムに選択
          final requestedCount = 5 + randomIndex(6, 'territoryCount');

          // 空きマスが少ない場合は残り全部
          final changeCount = requestedCount < emptyIndices.length
              ? requestedCount
              : emptyIndices.length;

          int myAddedCount = 0;
          int friendAddedCount = 0;

          // 選択した空きマスを1または2にする
          for (int i = 0; i < changeCount; i++) {
            final index = emptyIndices[i];

            final owner = randomIndex(2, 'territoryOwner$i') + 1;

            updatedCells[index] = owner;

            if (owner == myCellValue) {
              myAddedCount++;
            } else {
              friendAddedCount++;
            }
          }

          // cellsを更新
          transaction.update(territoryRef!, {
            'cells': updatedCells,
          });

          resultText = 'テリトリーに謎の変化が発生した！\n'
              '$changeCountマスがランダムに変化！\n'
              '$myName側：$myAddedCountマス\n'
              '$friendName側：$friendAddedCountマス';
        }

        // =====================================
        // ⑮ 自分のポイントを更新
        // =====================================

        transaction.update(myRef, {
          'points': finalMyPoints,
        });

        // =====================================
        // ⑯ 友達のポイントを更新
        // =====================================

        if (newFriendPoints != null) {
          transaction.update(friendRef!, {
            'points': newFriendPoints,
          });
        }

        // =====================================
        // ⑰ 友達にメッセージを送信
        // =====================================

        if (event == 'sendMessage') {
          transaction.set(messageRef, {
            'chatId': selectedChatId!,
            'senderId': myUid,
            'receiverId': friendUid!,
            'text': messageText!,
            'cycle': cycle,
            'createdAt': FieldValue.serverTimestamp(),
          });

          transaction.update(chatRef!, {
            'lastMessage': messageText!,
            'lastMessageAt': FieldValue.serverTimestamp(),
            'lastMessageCycle': cycle,
          });

          resultText = '$friendNameに謎のメッセージを送信した！';
        }

        // =====================================
        // ⑱ 結果を返す
        // =====================================

        return resultText;
      },
    );

    return result;
  } catch (e) {
    return 'エラーが発生しました。処理が完了したか確認してください。';
  }
}

// Set your action name, define your arguments and return parameter,
// and then add the boilerplate code using the `</>` button on the right!
