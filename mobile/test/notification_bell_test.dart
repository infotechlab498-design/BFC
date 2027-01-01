import 'package:bfc/core/alarm/notification_bell_service.dart';
import 'package:bfc/domain/models/bfc_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('new unread notifications are detected after the first snapshot', () {
    const previous = [
      AppNotification(
        id: 'n1',
        title: 'Order created',
        body: 'Waiting',
        timeAgo: 'now',
        isUnread: true,
      ),
    ];
    const next = [
      AppNotification(
        id: 'n2',
        title: 'Kitchen accepted',
        body: 'Preparing',
        timeAgo: 'now',
        isUnread: true,
      ),
      AppNotification(
        id: 'n1',
        title: 'Order created',
        body: 'Waiting',
        timeAgo: 'now',
        isUnread: true,
      ),
    ];

    final arrived = newlyArrivedItems(
      previous: previous,
      next: next,
      idOf: (item) => item.id,
      isUnread: (item) => item.isUnread,
    );

    expect(arrived.map((item) => item.id), ['n2']);
  });

  test('already seen notifications do not ring again', () {
    const items = [
      AppNotification(
        id: 'n1',
        title: 'Order created',
        body: 'Waiting',
        timeAgo: 'now',
        isUnread: true,
      ),
    ];

    expect(
      newlyArrivedItems(
        previous: items,
        next: items,
        idOf: (item) => item.id,
        isUnread: (item) => item.isUnread,
      ),
      isEmpty,
    );
  });
}
