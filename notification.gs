
// ========================================
// ごじ 通知システム
// ========================================

const PROJECT_ID = 'goji-ysq1mn';


// ========================================
// ① UIDからユーザー情報を取得
// ========================================

function getUserInfo(uid) {
  const url =
    'https://firestore.googleapis.com/v1/projects/' +
    PROJECT_ID +
    '/databases/(default)/documents:runQuery';

  const query = {
    structuredQuery: {
      from: [{ collectionId: 'users' }],
      where: {
        fieldFilter: {
          field: { fieldPath: 'uid' },
          op: 'EQUAL',
          value: { stringValue: uid }
        }
      },
      limit: 1
    }
  };

  const response = UrlFetchApp.fetch(url, {
    method: 'post',
    contentType: 'application/json',
    headers: {
      Authorization: 'Bearer ' + ScriptApp.getOAuthToken()
    },
    payload: JSON.stringify(query)
  });

  const result = JSON.parse(response.getContentText());

  if (!result[0] || !result[0].document) {
    return null;
  }

  const fields = result[0].document.fields || {};

  return {
    email: fields.email?.stringValue || '',
    name: fields.display_name?.stringValue || 'ユーザー',

    // 設定がないユーザーはON扱い
    notificationEnabled:
      fields.notificationEnabled?.booleanValue !== false
  };
}


// ========================================
// ② 新しいDMを確認して通知
// ========================================

function checkNewMessages() {
  const properties = PropertiesService.getScriptProperties();

  const lastChecked = properties.getProperty('lastChecked');

  if (!lastChecked) {
    Logger.log('通知開始時刻が未設定です');
    return;
  }

  let checkpoint = new Date(lastChecked).getTime();

  let checkpointIds = JSON.parse(
    properties.getProperty('lastCheckedIds') || '[]'
  );

  const url =
    'https://firestore.googleapis.com/v1/projects/' +
    PROJECT_ID +
    '/databases/(default)/documents:runQuery';

  const query = {
    structuredQuery: {
      from: [{ collectionId: 'messages' }],
      where: {
        fieldFilter: {
          field: { fieldPath: 'createdAt' },
          op: 'GREATER_THAN_OR_EQUAL',
          value: { timestampValue: lastChecked }
        }
      },
      orderBy: [
        {
          field: { fieldPath: 'createdAt' },
          direction: 'ASCENDING'
        }
      ],
      limit: 100
    }
  };

  const response = UrlFetchApp.fetch(url, {
    method: 'post',
    contentType: 'application/json',
    headers: {
      Authorization: 'Bearer ' + ScriptApp.getOAuthToken()
    },
    payload: JSON.stringify(query)
  });

  const results = JSON.parse(response.getContentText());

  for (const item of results) {
    if (!item.document) continue;

    const doc = item.document;
    const fields = doc.fields || {};

    const messageId = doc.name.split('/').pop();
    const createdAt = fields.createdAt?.timestampValue;

    if (!createdAt) continue;

    const messageTime = new Date(createdAt).getTime();

    if (messageTime < checkpoint) continue;

    if (
      messageTime === checkpoint &&
      checkpointIds.includes(messageId)
    ) {
      continue;
    }

    const senderId = fields.senderId?.stringValue;
    const receiverId = fields.receiverId?.stringValue;

    if (!senderId || !receiverId) continue;

    // 自分自身への送信は通知しない
    if (senderId === receiverId) {
      updateMessageCheckpoint(
        properties,
        messageTime,
        messageId,
        checkpoint,
        checkpointIds
      );

      checkpoint = messageTime;
      checkpointIds = JSON.parse(
        properties.getProperty('lastCheckedIds') || '[]'
      );

      continue;
    }

    // 受信者の情報を取得
    const receiver = getUserInfo(receiverId);

    if (!receiver) {
      Logger.log('受信者が見つかりません: ' + messageId);
      break;
    }

    // 通知OFFなら送信しない
    if (!receiver.notificationEnabled) {
      Logger.log('通知OFFのためスキップ: ' + messageId);

      updateMessageCheckpoint(
        properties,
        messageTime,
        messageId,
        checkpoint,
        checkpointIds
      );

      checkpoint = messageTime;
      checkpointIds = JSON.parse(
        properties.getProperty('lastCheckedIds') || '[]'
      );

      continue;
    }

    // メールアドレスがない場合はスキップ
    if (!receiver.email) {
      Logger.log('受信者のメールアドレスがありません');

      updateMessageCheckpoint(
        properties,
        messageTime,
        messageId,
        checkpoint,
        checkpointIds
      );

      checkpoint = messageTime;
      checkpointIds = JSON.parse(
        properties.getProperty('lastCheckedIds') || '[]'
      );

      continue;
    }

    // 送信者の名前を取得
    const sender = getUserInfo(senderId);

    const senderName = sender?.name || 'ユーザー';

    try {
      MailApp.sendEmail(
        receiver.email,
        'ごじ：新しいDMが届きました',
        senderName + 'さんから新しいメッセージが届きました！',
        {
          name: 'ごじ'
        }
      );

      Logger.log('DM通知を送信しました');

      updateMessageCheckpoint(
        properties,
        messageTime,
        messageId,
        checkpoint,
        checkpointIds
      );

      checkpoint = messageTime;
      checkpointIds = JSON.parse(
        properties.getProperty('lastCheckedIds') || '[]'
      );

    } catch (error) {
      Logger.log('メール送信エラー: ' + error);
      break;
    }
  }
}


// ========================================
// ③ DM処理済み時刻を保存
// ========================================

function updateMessageCheckpoint(
  properties,
  messageTime,
  messageId,
  checkpoint,
  checkpointIds
) {
  if (messageTime > checkpoint) {
    checkpoint = messageTime;
    checkpointIds = [messageId];

  } else if (!checkpointIds.includes(messageId)) {
    checkpointIds.push(messageId);
  }

  properties.setProperty(
    'lastChecked',
    new Date(checkpoint).toISOString()
  );

  properties.setProperty(
    'lastCheckedIds',
    JSON.stringify(checkpointIds)
  );
}


// ========================================
// ④ 17時の一斉通知
// ========================================

function send17NotificationToAll() {
  let pageToken = null;

  let sentCount = 0;
  let skippedCount = 0;

  do {
    let url =
      'https://firestore.googleapis.com/v1/projects/' +
      PROJECT_ID +
      '/databases/(default)/documents/users?pageSize=1000';

    if (pageToken) {
      url += '&pageToken=' + encodeURIComponent(pageToken);
    }

    const response = UrlFetchApp.fetch(url, {
      method: 'get',
      headers: {
        Authorization: 'Bearer ' + ScriptApp.getOAuthToken()
      },
      muteHttpExceptions: true
    });

    if (response.getResponseCode() !== 200) {
      Logger.log('ユーザー取得エラー: ' + response.getContentText());
      return;
    }

    const data = JSON.parse(response.getContentText());
    const users = data.documents || [];

    for (const user of users) {
      const fields = user.fields || {};

      const email = fields.email?.stringValue;

      if (!email) continue;

      // 通知OFFのユーザーはスキップ
      if (fields.notificationEnabled?.booleanValue === false) {
        skippedCount++;
        continue;
      }

      try {
        MailApp.sendEmail(
          email,
          'ごじの新しい1日が始まりました！',
          '今日の5文字を投稿して、友達の投稿をチェックしよう！\n\nごじ',
          {
            name: 'ごじ'
          }
        );

        sentCount++;

      } catch (error) {
        Logger.log('送信エラー: ' + error);
      }
    }

    pageToken = data.nextPageToken || null;

  } while (pageToken);

  Logger.log('17時通知送信完了: ' + sentCount + '人');
  Logger.log('通知OFFによるスキップ: ' + skippedCount + '人');
}


// ========================================
// ⑤ 毎日17時に一度だけ通知
// ========================================

function check17Notification() {
  const now = new Date();

  const hour = Number(
    Utilities.formatDate(now, 'Asia/Tokyo', 'HH')
  );

  if (hour !== 17) return;

  const today = Utilities.formatDate(
    now,
    'Asia/Tokyo',
    'yyyy-MM-dd'
  );

  const properties = PropertiesService.getScriptProperties();

  // 17時の一斉通知
  if (
    properties.getProperty('last17Notification') !== today
  ) {
    send17NotificationToAll();

    properties.setProperty(
      'last17Notification',
      today
    );

    Logger.log('今日の17時通知が完了しました');
  }

  // 古いDMを削除
  try {
    deleteOldMessages();
  } catch (error) {
    Logger.log('DM削除エラー: ' + error);
  }
}

// ========================================
// ⑥ 通知開始時刻を初期設定
// ========================================

function setupNotification() {
  const properties = PropertiesService.getScriptProperties();

  properties.setProperty(
    'lastChecked',
    new Date().toISOString()
  );

  properties.setProperty(
    'lastCheckedIds',
    '[]'
  );

  Logger.log('通知の開始時刻を保存しました');
}

// ========================================
// ⑦ 古いDM・投稿を完全削除
// ========================================

function deleteOldMessages() {
  const properties = PropertiesService.getScriptProperties();
  const now = new Date();

  // 日本時間17時を境目にサイクルを判定
  const cycleDate = new Date(
    now.getTime() - 17 * 60 * 60 * 1000
  );

  const currentCycle = Utilities.formatDate(
    cycleDate,
    'Asia/Tokyo',
    'yyyy-MM-dd'
  );

  const baseUrl =
    'https://firestore.googleapis.com/v1/projects/' +
    PROJECT_ID +
    '/databases/(default)/documents';

  const headers = {
    Authorization: 'Bearer ' + ScriptApp.getOAuthToken()
  };

  Logger.log('削除処理を開始します');
  Logger.log('現在のサイクル：' + currentCycle);

  // ========================================
  // ① pointthefts削除（独立管理）
  // ========================================

  if (
    properties.getProperty('lastPointTheftCleanup') !== currentCycle
  ) {
    const count = deleteOldPointThefts(currentCycle);

    properties.setProperty(
      'lastPointTheftCleanup',
      currentCycle
    );

    Logger.log('pointthefts削除: ' + count + '件');

  } else {
    Logger.log('pointtheftsは処理済みです');
  }

  // ========================================
  // ② DM・投稿の削除済みチェック
  // ========================================

  if (
    properties.getProperty('lastMessageCleanup') === currentCycle
  ) {
    Logger.log('DM・投稿は処理済みです');
    return;
  }

  const sevenDaysAgo =
    now.getTime() - 7 * 24 * 60 * 60 * 1000;

  const deleteNames = [];

  let messageCount = 0;
  let postCount = 0;

  // ========================================
  // ③ 古いデータを取得
  // ========================================

  function collectOldDocuments(collectionId, checkDocument) {
    let pageToken = null;

    do {
      let url = baseUrl + '/' + collectionId + '?pageSize=1000';

      if (pageToken) {
        url += '&pageToken=' + encodeURIComponent(pageToken);
      }

      const response = UrlFetchApp.fetch(url, {
        method: 'get',
        headers: headers,
        muteHttpExceptions: true
      });

      if (response.getResponseCode() !== 200) {
        throw new Error(
          collectionId + '取得エラー: ' +
          response.getContentText()
        );
      }

      const data = JSON.parse(response.getContentText());
      const documents = data.documents || [];

      for (const doc of documents) {
        if (checkDocument(doc.fields || {})) {
          deleteNames.push(doc.name);

          if (collectionId === 'messages') {
            messageCount++;
          } else if (collectionId === 'posts') {
            postCount++;
          }
        }
      }

      pageToken = data.nextPageToken || null;

    } while (pageToken);
  }

  // 前サイクルのDM
  collectOldDocuments('messages', function(fields) {
    const messageCycle = fields.cycle?.stringValue;

    return messageCycle && messageCycle < currentCycle;
  });

  // 7日以上経過した投稿
  collectOldDocuments('posts', function(fields) {
    const createdAt = fields.created_time?.timestampValue;

    if (!createdAt) return false;

    const postTime = new Date(createdAt).getTime();

    return !isNaN(postTime) && postTime < sevenDaysAgo;
  });

  // ========================================
  // ④ 400件ずつ削除
  // ========================================

  for (let i = 0; i < deleteNames.length; i += 400) {
    const batch = deleteNames.slice(i, i + 400);

    const response = UrlFetchApp.fetch(
      baseUrl + ':commit',
      {
        method: 'post',
        contentType: 'application/json',
        headers: headers,
        payload: JSON.stringify({
          writes: batch.map(name => ({
            delete: name
          }))
        }),
        muteHttpExceptions: true
      }
    );

    if (response.getResponseCode() !== 200) {
      throw new Error(
        '削除エラー: ' + response.getContentText()
      );
    }
  }

  // ========================================
  // ⑤ 削除完了を記録
  // ========================================

  properties.setProperty(
    'lastMessageCleanup',
    currentCycle
  );

  Logger.log('DM削除: ' + messageCount + '件');
  Logger.log('投稿削除: ' + postCount + '件');
  Logger.log('DM・投稿合計: ' + deleteNames.length + '件');
}

// ========================================
// ⑧ 古いポイント盗難データを削除
// ========================================

function deleteOldPointThefts(currentCycle) {
  const baseUrl =
    'https://firestore.googleapis.com/v1/projects/' +
    PROJECT_ID +
    '/databases/(default)/documents';

  const headers = {
    Authorization: 'Bearer ' + ScriptApp.getOAuthToken()
  };

  const deleteNames = [];
  let pageToken = null;

  // pointtheftsを全件取得
  do {
    let url = baseUrl + '/pointThefts?pageSize=1000';

    if (pageToken) {
      url += '&pageToken=' + encodeURIComponent(pageToken);
    }

    const response = UrlFetchApp.fetch(url, {
      method: 'get',
      headers: headers,
      muteHttpExceptions: true
    });

    if (response.getResponseCode() !== 200) {
      throw new Error(
        'pointthefts取得エラー: ' + response.getContentText()
      );
    }

    const data = JSON.parse(response.getContentText());
    const documents = data.documents || [];

    for (const doc of documents) {
      const fields = doc.fields || {};
      const cycle = fields.cycle?.stringValue;

      // 現在のサイクルより古いデータを削除対象にする
      if (cycle && cycle < currentCycle) {
        deleteNames.push(doc.name);
      }
    }

    pageToken = data.nextPageToken || null;

  } while (pageToken);

  // 400件ずつ削除
  for (let i = 0; i < deleteNames.length; i += 400) {
    const batch = deleteNames.slice(i, i + 400);

    const response = UrlFetchApp.fetch(
      baseUrl + ':commit',
      {
        method: 'post',
        contentType: 'application/json',
        headers: headers,
        payload: JSON.stringify({
          writes: batch.map(name => ({
            delete: name
          }))
        }),
        muteHttpExceptions: true
      }
    );

    if (response.getResponseCode() !== 200) {
      throw new Error(
        'pointthefts削除エラー: ' + response.getContentText()
      );
    }
  }

  return deleteNames.length;
}

function inspectPointThefts() {
  const url =
    'https://firestore.googleapis.com/v1/projects/' +
    PROJECT_ID +
    '/databases/(default)/documents/pointThefts?pageSize=10';

  const response = UrlFetchApp.fetch(url, {
    method: 'get',
    headers: {
      Authorization: 'Bearer ' + ScriptApp.getOAuthToken()
    },
    muteHttpExceptions: true
  });

  Logger.log('HTTPステータス: ' + response.getResponseCode());

  const data = JSON.parse(response.getContentText());
  const documents = data.documents || [];

  Logger.log('取得したpointthefts件数（最大10件）: ' + documents.length);

  for (const doc of documents) {
    Logger.log('--------------------');
    Logger.log('ドキュメント名: ' + doc.name);
    Logger.log('フィールド: ' + JSON.stringify(doc.fields || {}));
  }
}


function resetPointTheftCleanup() {
  PropertiesService
    .getScriptProperties()
    .deleteProperty('lastPointTheftCleanup');

  Logger.log('ポイント盗難データの削除済み記録をリセットしました');
}
