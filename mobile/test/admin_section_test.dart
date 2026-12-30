import 'package:bfc/domain/models/bfc_models.dart';
import 'package:bfc/features/admin/admin_json.dart';
import 'package:bfc/features/admin/admin_loader.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('all 25 admin sections have titles, groups, and subtitles', () {
    expect(AdminSection.values.length, 25);
    for (final section in AdminSection.values) {
      expect(section.title, isNotEmpty);
      expect(section.group, isNotEmpty);
      expect(section.subtitle, isNotEmpty);
      expect(AdminSectionX.parse(section.queryValue), section);
    }
    expect(AdminSectionX.parse('missing'), AdminSection.overview);
  });

  test('admin JSON parser keeps web maps and nested rows', () {
    final rows = adminRows([
      {'id': 'm1', 'name': 'Kitchen'},
      {'id': 'm2'},
    ]);
    expect(rows.length, 2);
    expect(adminText(rows.first, ['name']), 'Kitchen');
    expect(
      adminRows({
        'rows': [
          {'order_code': 'BFC-1'},
        ],
      }).single['order_code'],
      'BFC-1',
    );
  });

  test('unavailable admin copy never presents demo rows as live data', () {
    expect(
      adminUnavailableMessage(AdminSection.finance),
      contains('No demo rows are shown as live data'),
    );
  });
}
