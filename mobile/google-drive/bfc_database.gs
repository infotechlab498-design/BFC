/**
 * BFC Google Drive database.
 * Bind this script to the BFC Database spreadsheet, then deploy as a web app
 * that executes as the owner. Store WRITE_TOKEN in Script Properties.
 *
 * GET  ?action=list&table=products
 * POST { action: "upsert", table, row, token }
 * POST { action: "replace", table, rows, token }
 *
 * Catalog tables can be listed without a token. Orders and all writes need
 * WRITE_TOKEN.
 */

var TABLES = {
  merchants: ['id', 'name', 'city', 'area', 'is_active', 'is_open', 'approval_status', 'updated_at'],
  products: ['id', 'merchant_id', 'title', 'description', 'price_pkr', 'image_url', 'category_id', 'is_available', 'approval_status', 'updated_at'],
  deals: ['id', 'merchant_id', 'title', 'description', 'price_pkr', 'image_url', 'area_id', 'approval_status', 'updated_at'],
  areas: ['id', 'city', 'name', 'display_label', 'radius_km', 'is_active', 'updated_at'],
  coverage: ['merchant_id', 'area_id', 'is_active', 'radius_km', 'updated_at'],
  orders: ['id', 'merchant_id', 'customer_id', 'area_id', 'status', 'total_pkr', 'created_at', 'updated_at']
};

var PUBLIC_LIST_TABLES = {
  merchants: true,
  products: true,
  deals: true,
  areas: true,
  coverage: true
};

function setupDatabase() {
  Object.keys(TABLES).forEach(function (table) {
    sheetFor_(table);
  });
  var ss = SpreadsheetApp.getActiveSpreadsheet();
  var leftover = ss.getSheetByName('Sheet1');
  if (leftover && ss.getSheets().length > 1) {
    ss.deleteSheet(leftover);
  }
}

function doGet(e) {
  return json_(handle_(e && e.parameter ? e.parameter : {}));
}

function doPost(e) {
  var body = {};
  try {
    body = JSON.parse((e && e.postData && e.postData.contents) || '{}');
  } catch (err) {
    return json_({ ok: false, error: 'INVALID_JSON' });
  }
  return json_(handle_(body));
}

function handle_(input) {
  var action = String(input.action || 'list');
  var table = String(input.table || '');
  if (action === 'ping') {
    return { ok: true, tables: Object.keys(TABLES) };
  }
  if (!TABLES[table]) {
    return { ok: false, error: 'UNKNOWN_TABLE' };
  }
  if (action === 'list') {
    if (!PUBLIC_LIST_TABLES[table] && !authorized_(input.token)) {
      return { ok: false, error: 'UNAUTHORIZED' };
    }
    return { ok: true, table: table, rows: readTable_(table) };
  }
  if (!authorized_(input.token)) {
    return { ok: false, error: 'UNAUTHORIZED' };
  }
  if (action === 'upsert') {
    upsertRow_(table, input.row || {});
    return { ok: true, table: table };
  }
  if (action === 'replace') {
    replaceTable_(table, input.rows || []);
    return { ok: true, table: table, count: (input.rows || []).length };
  }
  return { ok: false, error: 'UNKNOWN_ACTION' };
}

function authorized_(token) {
  var expected = PropertiesService.getScriptProperties().getProperty('WRITE_TOKEN') || '';
  return expected && String(token || '') === expected;
}

function sheetFor_(table) {
  var ss = SpreadsheetApp.getActiveSpreadsheet();
  var sheet = ss.getSheetByName(table);
  if (!sheet) {
    sheet = ss.insertSheet(table);
  }
  var headers = TABLES[table];
  var first = sheet.getRange(1, 1, 1, headers.length).getValues()[0];
  if (String(first[0] || '') !== headers[0]) {
    sheet.clear();
    sheet.getRange(1, 1, 1, headers.length).setValues([headers]);
  }
  return sheet;
}

function readTable_(table) {
  var sheet = sheetFor_(table);
  var headers = TABLES[table];
  var lastRow = sheet.getLastRow();
  if (lastRow < 2) return [];
  var values = sheet.getRange(2, 1, lastRow - 1, headers.length).getValues();
  return values
    .filter(function (row) { return String(row[0] || '').trim() !== ''; })
    .map(function (row) {
      var item = {};
      headers.forEach(function (header, index) {
        item[header] = row[index];
      });
      return item;
    });
}

function rowKey_(table, row) {
  if (table === 'coverage') {
    return String(row.merchant_id || '') + '|' + String(row.area_id || '');
  }
  return String(row.id || '');
}

function valuesFor_(table, row) {
  return TABLES[table].map(function (header) {
    var value = row[header];
    return value == null ? '' : value;
  });
}

function upsertRow_(table, row) {
  var key = rowKey_(table, row);
  if (!key || key === '|') {
    throw new Error('ROW_KEY_REQUIRED');
  }
  var sheet = sheetFor_(table);
  var headers = TABLES[table];
  var lastRow = sheet.getLastRow();
  var target = lastRow + 1;
  if (lastRow >= 2) {
    var values = sheet.getRange(2, 1, lastRow - 1, headers.length).getValues();
    for (var i = 0; i < values.length; i++) {
      var existing = {};
      headers.forEach(function (header, index) {
        existing[header] = values[i][index];
      });
      if (rowKey_(table, existing) === key) {
        target = i + 2;
        break;
      }
    }
  }
  sheet.getRange(target, 1, 1, headers.length).setValues([valuesFor_(table, row)]);
}

function replaceTable_(table, rows) {
  var sheet = sheetFor_(table);
  var headers = TABLES[table];
  sheet.clear();
  sheet.getRange(1, 1, 1, headers.length).setValues([headers]);
  if (!rows.length) return;
  var values = rows.map(function (row) { return valuesFor_(table, row || {}); });
  sheet.getRange(2, 1, values.length, headers.length).setValues(values);
}

function json_(payload) {
  return ContentService
    .createTextOutput(JSON.stringify(payload))
    .setMimeType(ContentService.MimeType.JSON);
}
