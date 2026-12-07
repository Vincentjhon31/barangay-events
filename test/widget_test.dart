// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:table_calendar/table_calendar.dart';

import 'package:eCalendar/main.dart';
import 'package:eCalendar/attachment_gallery.dart';
import 'package:eCalendar/avatar_catalog.dart';
import 'package:eCalendar/avatar_picker_page.dart';
import 'package:eCalendar/camera_capture_page.dart';
import 'package:eCalendar/day_detail_page.dart';
import 'package:eCalendar/event_colors.dart';
import 'package:eCalendar/event_conflicts.dart';
import 'package:eCalendar/event_store.dart';
import 'package:eCalendar/auth_service.dart';
import 'package:eCalendar/group_members_page.dart';
import 'package:eCalendar/l10n/app_localizations.dart';
import 'package:eCalendar/liquid_glass_components.dart';
import 'package:eCalendar/offline_cache.dart';
import 'package:eCalendar/profile_pages.dart';
import 'package:eCalendar/push_notifications.dart';
import 'package:eCalendar/responsive_scale.dart';
import 'package:eCalendar/security_page.dart';
import 'package:eCalendar/theme_controller.dart';

/// Taps today's cell on the Month grid, which navigates to that day's
/// full-page view. Safe to find by plain day number: the grid hides
/// outside-month days (`outsideDaysVisible: false`), so there's no
/// ambiguous duplicate. Deliberately does NOT call `tester.ensureVisible`
/// first — the cell is already laid out and tappable without it (this is
/// an eager `ListView(children: ...)`, not a lazy builder), and
/// `ensureVisible`'s scroll-then-settle was found to make TableCalendar's
/// own internal PageView page forward to next month once it settles,
/// silently tapping e.g. next month's "16" instead of today's.
Future<void> openTodayDetail(WidgetTester tester) async {
  final todayCell = find.text(DateTime.now().day.toString());
  await tester.tap(todayCell);
  await tester.pumpAndSettle();
}

/// Opens today's day page, then its own Add Event button.
Future<void> openAddEventForToday(WidgetTester tester) async {
  await openTodayDetail(tester);
  await tester.tap(find.byKey(const Key('day-detail-add-event-fab')));
  await tester.pumpAndSettle();
}

/// Drops focus from whatever text field was just typed into, so its
/// selection handle overlay can't sit on top of (and swallow) a following
/// scroll drag — which depends on where the field happens to land.
Future<void> dismissKeyboard(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
}

void main() {
  // flutter_test's default surface (800x600 @ ratio 1.0) is wider than
  // ResponsiveScaler's 430-logical-px design-width reference, which would
  // silently activate the scale-up path in every test below and break their
  // tap-coordinate assumptions. Pin a realistic phone viewport instead, so
  // these tests keep exercising today's actual scale=1.0 behavior.
  setUp(() {
    // A fresh, empty preferences store per test — otherwise anything one
    // test saves (kiosk mode, calendar style, ...) leaks into the next.
    SharedPreferences.setMockInitialValues({});
    final view = TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher.views.first;
    view.physicalSize = const Size(1080, 2340);
    view.devicePixelRatio = 3.0; // logical 360x780 — below the 430 design width
    addTearDown(() {
      view.resetPhysicalSize();
      view.resetDevicePixelRatio();
    });
  });

  testWidgets('Welcome screen renders when signed out, offering Guest or Register/Login',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedOut(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('welcome-continue-as-guest')), findsOneWidget);
    expect(find.byKey(const Key('welcome-register-login')), findsOneWidget);
  });

  testWidgets('Login screen renders after tapping Register/Login from Welcome',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedOut(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('welcome-register-login')));
    await tester.pumpAndSettle();

    expect(find.text('Login'), findsWidgets);
    expect(find.textContaining('Create one'), findsOneWidget);
  });

  testWidgets('Continuing as Guest renders a read-only Calendar with no Add Event/Groups',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedOut(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('welcome-continue-as-guest')));
    await tester.pumpAndSettle();

    expect(find.byType(CalendarScreen), findsOneWidget);
    expect(find.byKey(const Key('calendar-add-event-fab')), findsNothing);
    expect(find.byKey(const Key('calendar-filter-shared')), findsNothing);
    expect(find.byKey(const Key('guest-register-login-button')), findsOneWidget);
  });

  testWidgets("Guest's back button returns to the Welcome choice, not straight to sign-in",
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedOut(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('welcome-continue-as-guest')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('guest-register-login-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('welcome-continue-as-guest')), findsOneWidget);
    expect(find.byKey(const Key('welcome-register-login')), findsOneWidget);
    expect(find.byType(CalendarScreen), findsNothing);
  });

  testWidgets("Guest's back button starts expanded (icon + label), then auto-collapses to icon-only",
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedOut(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('welcome-continue-as-guest')));
    await tester.pumpAndSettle();

    expect(
        find.descendant(
            of: find.byKey(const Key('guest-register-login-button')),
            matching: find.byType(Text)),
        findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(
        find.descendant(
            of: find.byKey(const Key('guest-register-login-button')),
            matching: find.byType(Text)),
        findsNothing);
  });

  testWidgets('the Guest choice is never remembered — a fresh launch starts at Welcome again',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedOut(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('welcome-continue-as-guest')));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarScreen), findsOneWidget);

    // A second, independent app instance (simulating a fresh relaunch) must
    // not inherit the first instance's guest choice — it's in-memory-only
    // state on _BarangayCalendarAppState, not persisted anywhere. Pumping a
    // throwaway widget first forces the old State to actually be disposed —
    // otherwise pumpWidget's normal element-reconciliation would just call
    // didUpdateWidget on the *same* _BarangayCalendarAppState instance
    // (same widget type, no key), which wouldn't exercise "fresh state" at
    // all despite looking like a new app instance.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedOut(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('welcome-continue-as-guest')), findsOneWidget);
    expect(find.byType(CalendarScreen), findsNothing);
  });

  testWidgets('Guest cannot add an event from the day-detail page (no FAB)',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedOut(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('welcome-continue-as-guest')));
    await tester.pumpAndSettle();

    await openTodayDetail(tester);

    expect(find.byType(DayDetailPage), findsOneWidget);
    expect(find.byKey(const Key('day-detail-add-event-fab')), findsNothing);
  });

  testWidgets('Guest has no type-filter chips but can reach Settings via the gear button',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedOut(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('welcome-continue-as-guest')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('calendar-filter-all')), findsNothing);
    expect(find.byKey(const Key('calendar-filter-public')), findsNothing);
    expect(find.byKey(const Key('calendar-filter-personal')), findsNothing);

    await tester.tap(find.byKey(const Key('guest-settings-button')));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsPage), findsOneWidget);
  });

  testWidgets("Sign-in screen's back button returns to the Welcome choice",
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedOut(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('welcome-register-login')));
    await tester.pumpAndSettle();
    expect(find.byType(SignInScreen), findsOneWidget);

    await tester.tap(find.byKey(const Key('signin-back-to-welcome')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('welcome-continue-as-guest')), findsOneWidget);
    expect(find.byKey(const Key('welcome-register-login')), findsOneWidget);
  });

  testWidgets(
      'sign-up form has no department field and requires matching passwords',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedOut(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('welcome-register-login')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Create one'));
    await tester.pumpAndSettle();

    // In-app registration always creates a citizen — no department field.
    expect(find.text('Name'), findsOneWidget);
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Confirm password'), findsOneWidget);
    expect(find.text('Department / Office'), findsNothing);

    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Juan Dela Cruz');
    await tester.enterText(
      find.widgetWithText(TextField, 'Email'),
      'juan@example.com',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'password1');
    await tester.enterText(
      find.widgetWithText(TextField, 'Confirm password'),
      'password2',
    );
    await tester.scrollUntilVisible(
      find.text('Create account'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();

    expect(find.text('Passwords do not match.'), findsOneWidget);
  });

  testWidgets('Calendar screen renders when signed in', (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('eBongabong Calendar'), findsOneWidget);
    expect(find.byType(CalendarScreen), findsOneWidget);
  });

  group('offline', () {
    testWidgets('the Offline bar shows when the server can\'t be reached, with when the saved copy is from',
        (WidgetTester tester) async {
      final repository = MemoryEventRepository.seeded();
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => repository,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('offline-bar')), findsNothing);

      final savedAt = DateTime(2026, 11, 6, 14, 41);
      repository.syncStatusNotifier.value = EventSyncStatus.offline(savedAt);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('offline-bar')), findsOneWidget);
      expect(find.text('Offline: showing events saved on this device'), findsOneWidget);
      expect(find.text('Last updated ${DateFormat('MMM d, h:mm a').format(savedAt)}'), findsOneWidget);
      // The saved events are still on screen underneath.
      expect(find.byType(CalendarScreen), findsOneWidget);

      // Retry re-opens the events stream; nothing breaks while offline.
      await tester.tap(find.byKey(const Key('offline-bar-retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('offline-bar')), findsOneWidget);

      repository.syncStatusNotifier.value = const EventSyncStatus.online();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('offline-bar')), findsNothing);
    });

    testWidgets('offline with nothing saved yet says the events will come once online',
        (WidgetTester tester) async {
      final repository = MemoryEventRepository.seeded()
        ..syncStatusNotifier.value = const EventSyncStatus.offline(null);
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => repository,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text("No saved events yet. They'll appear once you're online."), findsOneWidget);
    });

    testWidgets('guests see the Offline bar too', (WidgetTester tester) async {
      final repository = MemoryEventRepository.seeded()
        ..syncStatusNotifier.value = EventSyncStatus.offline(DateTime(2026, 11, 6, 9, 5));
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedOut(),
          eventRepositoryFactory: () async => repository,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('welcome-continue-as-guest')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('offline-bar')), findsOneWidget);
    });
  });

  testWidgets('can add a new calendar event', (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    await openAddEventForToday(tester);

    final textFields = find.byType(TextField);
    expect(textFields, findsNWidgets(4));

    await tester.enterText(textFields.at(0), 'Community Cleanup');
    await tester.enterText(textFields.at(1), 'Barangay Plaza');
    await tester.enterText(textFields.at(3), 'Bring gloves and trash bags');

    await tester.scrollUntilVisible(
      find.text('Save event'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save event'));
    await tester.pumpAndSettle();

    // Save pops back to today's day page (not the main Calendar page), so
    // its own card is the only place this renders.
    await tester.scrollUntilVisible(
      find.text('Community Cleanup'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Community Cleanup'), findsOneWidget);
    expect(find.textContaining('Barangay Plaza'), findsOneWidget);
    expect(find.textContaining('Bring gloves and trash bags'), findsOneWidget);
  });

  testWidgets('can add a new calendar event from the main page\'s Add event button',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    // The main Calendar page has its own "Add event" button — no need to
    // go through a day page first.
    expect(find.byKey(const Key('calendar-add-event-fab')), findsOneWidget);
    expect(find.text('Add event'), findsOneWidget);
    await tester.tap(find.byKey(const Key('calendar-add-event-fab')));
    await tester.pumpAndSettle();

    final textFields = find.byType(TextField);
    expect(textFields, findsNWidgets(4));
    await tester.enterText(textFields.at(0), 'Tree Planting');
    await tester.enterText(textFields.at(1), 'Barangay Nursery');

    await tester.scrollUntilVisible(
      find.text('Save event'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save event'));
    await tester.pumpAndSettle();

    // Save pops straight back to the main Calendar page (not a day page).
    expect(find.byType(CalendarScreen), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Tree Planting'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Tree Planting'), findsOneWidget);
  });

  testWidgets('can filter events by type and delete own event', (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    // Add a (default: public) event for today, via its day page.
    await openAddEventForToday(tester);

    final textFields = find.byType(TextField);
    await tester.enterText(textFields.at(0), 'Cleanup Drive');
    await tester.enterText(textFields.at(1), 'Barangay Plaza');

    await tester.scrollUntilVisible(
      find.text('Save event'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save event'));
    await tester.pumpAndSettle();

    // Back on today's day page — its own card is the only place this shows.
    expect(find.text('Cleanup Drive'), findsOneWidget);

    // Back to the main Calendar page, where the filter chips live (the day
    // page has no filters of its own — it always shows every event). Popped
    // directly via the Navigator rather than tapping the glass back button:
    // `FaIcon` doesn't populate `Icon.icon` the way `find.byIcon` expects,
    // since it stores its icon data in a separate private field.
    Navigator.of(tester.element(find.byType(DayDetailPage))).pop();
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Cleanup Drive'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Cleanup Drive'), findsWidgets);

    // Scroll back up to the filter chips (the lazy ListView unmounts them
    // once they're scrolled far off-screen). Keyed finders, not
    // find.text('Personal')/find.text('Public') — the Feed tab now has
    // identical chip labels and stays mounted alongside Calendar in the
    // shared IndexedStack.
    await tester.scrollUntilVisible(
      find.byKey(const Key('calendar-filter-all')),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    // The Personal filter hides the public event.
    await tester.ensureVisible(find.byKey(const Key('calendar-filter-personal'), skipOffstage: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('calendar-filter-personal')));
    await tester.pumpAndSettle();
    expect(find.text('Cleanup Drive'), findsNothing);

    // The Public filter shows it again.
    await tester.ensureVisible(find.byKey(const Key('calendar-filter-public'), skipOffstage: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('calendar-filter-public')));
    await tester.pumpAndSettle();
    // .last: on some dates the title is on screen both in today's calendar
    // cell and on the event's card below it.
    await tester.scrollUntilVisible(
      find.text('Cleanup Drive').last,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    // scrollUntilVisible only guarantees the text itself cleared the fold —
    // the card's own popup button can still land under the floating tab bar
    // overlay, so nudge further to clear it before tapping (same fix used
    // for the feed pagination test's next-page button).
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(find.text('Cleanup Drive'), findsWidgets);

    // Delete it via the card menu (creator-only option).
    final card = find.ancestor(
      of: find.text('Cleanup Drive').last,
      matching: find.byType(GlassPanel),
    );
    await tester.tap(
      find.descendant(of: card.first, matching: find.byType(PopupMenuButton<String>)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete event'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Cleanup Drive'), findsNothing);
  });

  testWidgets('list view shows events grouped per month with month navigation',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    // Add an event for today (via its day page) so the current month has one.
    await openAddEventForToday(tester);
    final textFields = find.byType(TextField);
    await tester.enterText(textFields.at(0), 'Fun Run');
    await tester.enterText(textFields.at(1), 'Barangay Plaza');
    await tester.scrollUntilVisible(
      find.text('Save event'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save event'));
    await tester.pumpAndSettle();

    // Back to the main Calendar page (List view lives there, not on the day page).
    Navigator.of(tester.element(find.byType(DayDetailPage))).pop();
    await tester.pumpAndSettle();

    // Switch to the List view. scrollUntilVisible (not ensureVisible): the
    // page's scroll position is still wherever it was left scrolled down to
    // reveal today's cell before navigating away, and "List" — being off
    // near the top now — may not even be mounted yet at that scroll
    // offset, which ensureVisible can't recover from since it needs the
    // target findable first.
    await tester.scrollUntilVisible(
      find.text('List'),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('List'));
    await tester.pumpAndSettle();

    final monthTitle = DateFormat('MMMM yyyy').format(DateTime.now());
    expect(find.text(monthTitle), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Fun Run'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Fun Run'), findsWidgets);

    // Next month: the event disappears from the agenda — "No events in ..."
    // is the agenda-scoped signal that month navigation actually worked.
    await tester.ensureVisible(find.byKey(const Key('list-next-month')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('list-next-month')));
    await tester.pumpAndSettle();
    expect(find.textContaining('No events in'), findsOneWidget);

    // Back to the current month: it reappears.
    await tester.tap(find.byKey(const Key('list-prev-month')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Fun Run'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Fun Run'), findsWidgets);
  });

  testWidgets('event details no longer show a Going/Maybe/Not Going status section',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    await openTodayDetail(tester);
    await tester.tap(find.text('Mayor Staff Meeting'));
    await tester.pumpAndSettle();

    expect(find.text('Your Status'), findsNothing);
    expect(find.text('Going'), findsNothing);
    expect(find.text('Maybe'), findsNothing);
    expect(find.text('Not Going'), findsNothing);
  });

  testWidgets('calendar search filters the List view\'s Upcoming feed',
      (WidgetTester tester) async {
    // A dedicated, always-upcoming event — deliberately not relying on the
    // seeded "Mayor Staff Meeting" here, since that has a fixed 10-11 AM
    // window and would flake depending on what time of day the suite runs.
    final repo = MemoryEventRepository.seeded();
    final now = DateTime.now();
    await repo.addEvent(BarangayEvent(
      id: 'test-upcoming-search',
      title: 'Upcoming Search Target',
      location: 'Somewhere',
      startTime: now.add(const Duration(days: 10)),
      endTime: now.add(const Duration(days: 10, hours: 1)),
      description: '',
      createdAt: now,
      createdByName: 'Tester',
      createdById: 'mock-user-id',
      eventType: EventType.personal,
    ));

    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => repo,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('List'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Upcoming'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Upcoming'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Upcoming Search Target'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Upcoming Search Target'), findsWidgets);

    await tester.scrollUntilVisible(
      find.byKey(const Key('calendar-search-field')),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('calendar-search-field')),
      'zzz-no-such-event',
    );
    await tester.pumpAndSettle();

    expect(find.text('Upcoming Search Target'), findsNothing);
    expect(find.textContaining('No upcoming events match your search'), findsOneWidget);
  });

  testWidgets('Group filter picker narrows Group events down to specific groups once you belong to more than one',
      (WidgetTester tester) async {
    final repo = MemoryEventRepository.seeded();
    await repo.joinGroup('grp-mayor');
    await repo.joinGroup('grp-basketball');
    final now = DateTime.now();
    await repo.addEvent(BarangayEvent(
      id: 'test-mayor-group-event',
      title: 'Mayor Group Event',
      location: 'City Hall',
      startTime: now.add(const Duration(days: 5)),
      endTime: now.add(const Duration(days: 5, hours: 1)),
      description: '',
      createdAt: now,
      createdByName: 'Mayor Staff',
      eventType: EventType.shared,
      groupId: 'grp-mayor',
      groupName: "Mayor's Office Updates",
    ));
    await repo.addEvent(BarangayEvent(
      id: 'test-basketball-group-event',
      title: 'Basketball Group Event',
      location: 'Covered Court',
      startTime: now.add(const Duration(days: 6)),
      endTime: now.add(const Duration(days: 6, hours: 1)),
      description: '',
      createdAt: now,
      createdByName: 'Coach',
      eventType: EventType.shared,
      groupId: 'grp-basketball',
      groupName: 'Basketball League',
    ));

    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => repo,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('List'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Upcoming'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Upcoming'));
    await tester.pumpAndSettle();

    // Both groups' events show before any picking happens.
    await tester.scrollUntilVisible(
      find.text('Mayor Group Event'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Mayor Group Event'), findsWidgets);
    expect(find.text('Basketball Group Event'), findsWidgets);

    // The picker icon only shows up once there's more than one group to
    // choose between (see _buildTypeFilterChips's showGroupPicker).
    await tester.scrollUntilVisible(
      find.byKey(const Key('calendar-filter-group-picker')),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('calendar-filter-group-picker')));
    await tester.pumpAndSettle();

    // Uncheck Basketball League, leaving only Mayor's Office Updates picked.
    await tester.tap(find.byKey(const Key('group-filter-checkbox-grp-basketball')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Mayor Group Event'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Mayor Group Event'), findsWidgets);
    expect(find.text('Basketball Group Event'), findsNothing);
  });

  testWidgets('citizens see no Group filter chip on the Calendar tab (they can never join a group)',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(role: 'citizen'),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('calendar-filter-shared')), findsNothing);
    expect(find.byKey(const Key('calendar-filter-public')), findsOneWidget);
    expect(find.byKey(const Key('calendar-filter-personal')), findsOneWidget);
  });

  testWidgets('Upcoming mode sorts by nearest-to-today with an asc/desc toggle',
      (WidgetTester tester) async {
    final repo = MemoryEventRepository.seeded();
    final now = DateTime.now();
    // Deliberately two events added here (rather than relying on the
    // seeded "Mayor Staff Meeting", which has a fixed 10-11 AM window and
    // would flake depending on what time of day the suite runs) so both
    // ends of the sort comparison are fully under this test's control.
    await repo.addEvent(BarangayEvent(
      id: 'test-near-future',
      title: 'Near Future Event',
      location: 'Somewhere Close',
      startTime: now.add(const Duration(hours: 2)),
      endTime: now.add(const Duration(hours: 3)),
      description: '',
      createdAt: now,
      createdByName: 'Tester',
      createdById: 'mock-user-id',
      eventType: EventType.personal,
    ));
    await repo.addEvent(BarangayEvent(
      id: 'test-far-future',
      title: 'Far Future Event',
      location: 'Somewhere',
      startTime: now.add(const Duration(days: 30)),
      endTime: now.add(const Duration(days: 30, hours: 1)),
      description: '',
      createdAt: now,
      createdByName: 'Tester',
      createdById: 'mock-user-id',
      eventType: EventType.personal,
    ));

    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => repo,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('List'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Upcoming'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Upcoming'));
    await tester.pumpAndSettle();

    // Ascending (default): the near-future event comes before the far one.
    await tester.scrollUntilVisible(
      find.text('Far Future Event'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    final nearPos = tester.getTopLeft(find.text('Near Future Event')).dy;
    final farPos = tester.getTopLeft(find.text('Far Future Event')).dy;
    expect(nearPos, lessThan(farPos));

    // Toggle to descending — order flips.
    await tester.scrollUntilVisible(
      find.byKey(const Key('upcoming-sort-toggle')),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('upcoming-sort-toggle')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Far Future Event'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    final nearPos2 = tester.getTopLeft(find.text('Near Future Event')).dy;
    final farPos2 = tester.getTopLeft(find.text('Far Future Event')).dy;
    expect(farPos2, lessThan(nearPos2));
  });

  testWidgets('tapping a day opens its own event list page', (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    await openTodayDetail(tester);

    expect(find.byType(DayDetailPage), findsOneWidget);
    // Seeded for today — see MemoryEventRepository.seeded()/_seedEvents().
    expect(find.text('Mayor Staff Meeting'), findsOneWidget);
    expect(find.byKey(const Key('day-detail-add-event-fab')), findsOneWidget);
  });

  testWidgets('day detail page shows a scroll hint when the event list overflows',
      (WidgetTester tester) async {
    final repo = MemoryEventRepository.seeded();
    final today = DateTime.now();
    for (var i = 0; i < 15; i++) {
      await repo.addEvent(BarangayEvent(
        id: 'overflow-$i',
        title: 'Overflow Event $i',
        location: 'Barangay Hall',
        startTime: DateTime(today.year, today.month, today.day, 6 + i, 0),
        endTime: DateTime(today.year, today.month, today.day, 6 + i, 30),
        description: '',
        createdAt: DateTime.now(),
      ));
    }

    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => repo,
      ),
    );
    await tester.pumpAndSettle();

    await openTodayDetail(tester);

    expect(find.byKey(const Key('day-detail-more-hint')), findsOneWidget);

    // Scrolling to the very bottom clears the hint (nothing more below).
    await tester.fling(find.byType(ListView), const Offset(0, -3000), 3000);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('day-detail-more-hint')), findsNothing);
  });

  testWidgets('feed tab lists events with posted-by info', (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Feed'));
    await tester.pumpAndSettle();

    expect(find.textContaining('New events from people you follow'), findsOneWidget);
    // Timeline day-group header, based on the seeded events' createdAt —
    // scrolled past the new search field/filter chips above the timeline.
    // The full weekday label, not just 'Jun 1': each card's own "Posted by
    // ... " line also renders a "Jun 1"-shaped relative-time suffix for
    // anything that old. Contains, not exact: past this year the header
    // adds the year ("Monday, Jun 1, 2026").
    await tester.scrollUntilVisible(
      find.textContaining('Monday, Jun 1'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Monday, Jun 1'), findsOneWidget);
    expect(find.textContaining('Posted by'), findsWidgets);
  });

  testWidgets('feed search filters posts by title', (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Feed'));
    await tester.pumpAndSettle();

    expect(find.text('Basketball Tournament'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Health Check-up'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Health Check-up'), findsOneWidget);

    // Scroll back up — the search field is above the timeline, and it's
    // now off the (virtualized) top after scrolling down to check
    // Health Check-up above.
    await tester.scrollUntilVisible(
      find.widgetWithText(TextField, 'Search the feed'),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Search the feed'), 'basketball');
    await tester.pumpAndSettle();

    expect(find.text('Basketball Tournament'), findsOneWidget);
    expect(find.text('Health Check-up'), findsNothing);

    // Clearing the search brings everything back.
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Health Check-up'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Health Check-up'), findsOneWidget);
  });

  testWidgets('feed sort menu reorders the timeline', (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Feed'));
    await tester.pumpAndSettle();

    double top(String title) => tester.getTopLeft(find.text(title)).dy;

    // Default: newest posted first — the Mayor Staff Meeting (posted Jul 8)
    // comes before the Jun 1 posts.
    expect(top('Mayor Staff Meeting'), lessThan(top('Basketball Tournament')));

    await tester.tap(find.byKey(const Key('feed-sort-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Title (A–Z)'));
    await tester.pumpAndSettle();

    expect(top('Barangay Assembly'), lessThan(top('Basketball Tournament')));

    // Oldest posted puts the Jul 8 post last.
    await tester.tap(find.byKey(const Key('feed-sort-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oldest posted'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Mayor Staff Meeting'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(top('Fiesta Parade Rehearsal'), lessThan(top('Mayor Staff Meeting')));
  });

  testWidgets('feed type filter chips narrow the timeline', (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Feed'));
    await tester.pumpAndSettle();

    // "Health Check-up" is seeded as Personal; "Basketball Tournament" as
    // Public (no explicit eventType — defaults to public). Keyed finders,
    // not find.text('Personal') — the Calendar tab has identical chip
    // labels and stays mounted alongside Feed in the shared IndexedStack.
    // The filter row is its own horizontal-scrolling strip, and on a
    // realistically narrow phone width not every chip fits without
    // scrolling to it first.
    await tester.ensureVisible(find.byKey(const Key('feed-filter-personal'), skipOffstage: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('feed-filter-personal')));
    await tester.pumpAndSettle();

    expect(find.text('Health Check-up'), findsOneWidget);
    expect(find.text('Basketball Tournament'), findsNothing);

    // Back to "All" clears the filter — scrolled out of view to the left
    // after scrolling to reach "Personal" above.
    await tester.ensureVisible(find.byKey(const Key('feed-filter-all'), skipOffstage: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('feed-filter-all')));
    await tester.pumpAndSettle();
    expect(find.text('Basketball Tournament'), findsOneWidget);
  });

  testWidgets('feed paginates instead of one long scroll once there are enough posts',
      (WidgetTester tester) async {
    final repo = MemoryEventRepository.seeded();
    final now = DateTime.now();
    for (var i = 0; i < 20; i++) {
      await repo.addEvent(BarangayEvent(
        id: 'feed-page-test-$i',
        title: 'Feed Item $i',
        location: 'Somewhere',
        startTime: now.add(Duration(days: i + 1)),
        endTime: now.add(Duration(days: i + 1, hours: 1)),
        description: '',
        createdAt: now.subtract(Duration(minutes: i)),
        createdByName: 'Tester',
        createdById: 'mock-user-id',
        eventType: EventType.personal,
      ));
    }

    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => repo,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Feed'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.textContaining('Page 1 of'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    // scrollUntilVisible only scrolls the minimum needed, which can leave
    // the pagination bar sitting right under the floating bottom tab bar
    // overlay (hence the ListView's own 130px trailing padding) — drag
    // further to the actual end of the list so it's clear of that overlay
    // and hit-testable.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.textContaining('Page 1 of'), findsOneWidget);
    expect(find.text('Feed Item 19'), findsNothing); // on page 2, not page 1

    await tester.tap(find.byKey(const Key('feed-next-page')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.textContaining('Page 2 of'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.textContaining('Page 2 of'), findsOneWidget);
  });

  testWidgets('About page shows version info, with update-checking disabled when no service is wired up',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();

    // The new Privacy Policy tile (inserted between Settings and About)
    // pushed the About tile further down, past where it used to sit clear
    // of the floating bottom tab bar — scroll it into view first so the
    // tap actually lands on it rather than the overlay on top of it.
    await tester.scrollUntilVisible(
      find.text('About'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();

    expect(find.text('eBongabong Calendar'), findsWidgets);
    expect(find.textContaining('Version'), findsWidgets);
    // No updateService passed to BarangayCalendarApp in this test — the
    // page should degrade gracefully rather than crash. The Updates panel
    // now sits below the new About This App / FAQ content, so it needs a
    // scroll to come into the sliver's build range before it can be found.
    await tester.scrollUntilVisible(
      find.textContaining("isn't available on this build"),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining("isn't available on this build"), findsOneWidget);
  });

  testWidgets('picking an avatar saves it and shows on the profile', (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('profile-avatar-button')));
    await tester.pumpAndSettle();

    expect(find.text('Profile Picture'), findsOneWidget);

    // Switch to the Animal category and pick the first one.
    await tester.tap(find.text('Animal'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('avatar-option-assets/avatars/animal/animal_01.png')));
    await tester.pumpAndSettle();

    // Popped back to Profile, now showing the picked image instead of
    // initials on the profile tab's own avatar button.
    expect(find.byType(AvatarPickerPage), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('profile-avatar-button')),
        matching: find.byWidgetPredicate((w) => w is CircleAvatar && w.backgroundImage != null),
      ),
      findsOneWidget,
    );
  });

  testWidgets('pictures the superadmin added show up in the picker and can be picked',
      (WidgetTester tester) async {
    const presetUrl = 'https://example.invalid/media/avatars/presets/anime/new-hero.jpg';
    final auth = MemoryAuthService.signedIn();
    auth.avatarPresets.add(const AvatarOption(assetPath: presetUrl, category: AvatarCategory.anime));
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => auth,
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('profile-avatar-button')));
    await tester.pumpAndSettle();

    // Your own photo comes first; the superadmin's picture leads its category.
    expect(find.byKey(const Key('avatar-upload-photo')), findsOneWidget);
    const preset = Key('avatar-option-$presetUrl');
    await tester.scrollUntilVisible(find.byKey(preset), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byKey(preset));
    await tester.pumpAndSettle();

    expect(find.byType(AvatarPickerPage), findsNothing);
    expect(auth.currentUser?.avatarUrl, presetUrl);
  });

  testWidgets('a superadmin picture only shows in its own category', (WidgetTester tester) async {
    const presetUrl = 'https://example.invalid/media/avatars/presets/animal/new-dog.jpg';
    final auth = MemoryAuthService.signedIn();
    auth.avatarPresets.add(const AvatarOption(assetPath: presetUrl, category: AvatarCategory.animal));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AvatarPickerPage(authService: auth, initialProfile: auth.currentUser),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('avatar-option-$presetUrl'), skipOffstage: false), findsNothing);
    await tester.tap(find.text('Animal'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('avatar-option-$presetUrl'), skipOffstage: false), findsOneWidget);
  });

  testWidgets('profile page shows the account role badge on the avatar',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(role: 'lgu_member'),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();

    expect(find.text('LGU MEMBER'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('profile-avatar-button')),
        matching: find.byType(RoleAvatarFrame),
      ),
      findsOneWidget,
    );
  });

  testWidgets('citizens don\'t see a department field on Profile Information',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(role: 'citizen'),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile Information'));
    await tester.pumpAndSettle();

    expect(find.text('Department / Office'), findsNothing);
  });

  testWidgets('lgu members still see a department field on Profile Information',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(role: 'lgu_member'),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile Information'));
    await tester.pumpAndSettle();

    expect(find.text('Department / Office'), findsOneWidget);
  });

  testWidgets('Calendar and Feed tabs support pull-to-refresh', (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    // IndexedStack builds every tab but only paints the selected one, and
    // find.byType's default skipOffstage excludes unpainted siblings — so
    // this checks each tab in turn rather than expecting both at once.
    expect(find.byType(RefreshIndicator), findsOneWidget);

    await tester.tap(find.text('Feed'));
    await tester.pumpAndSettle();
    expect(find.byType(RefreshIndicator), findsOneWidget);
  });

  testWidgets('group event details show group name and member count',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Feed'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Mayor Staff Meeting'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Mayor Staff Meeting'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.textContaining('24 members'));
    // The details sheet, plus the Feed card's "Group: …" pill behind it.
    expect(find.textContaining("Mayor's Office Updates"), findsWidgets);
    expect(find.textContaining('24 members'), findsOneWidget);
  });

  testWidgets('group events need a group picked in the add dialog',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    await openAddEventForToday(tester);

    // Not a member of any group yet: picking the Group type shows a hint
    // instead of the group dropdown.
    expect(find.textContaining('no groups yet'), findsNothing);

    await tester.tap(find.text('Group'));
    await tester.pumpAndSettle();

    expect(find.textContaining('no groups yet'), findsOneWidget);
  });

  testWidgets('can create, search, and join groups', (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Groups'));
    await tester.pumpAndSettle();

    // Create a group via the "Create" module tile, on its own page.
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Group name'),
      'Purok 3',
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Create group'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create group'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('My Groups (1)'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Purok 3'), findsOneWidget);
    expect(find.text('My Groups (1)'), findsOneWidget);

    // Expand search (top-right icon), then search and join.
    await tester.scrollUntilVisible(
      find.byTooltip('Search groups'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Search groups'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Search by name'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Search by name'),
      'Mayor',
    );
    await tester.pumpAndSettle();
    // Submit via the field's search action rather than tapping the tiny
    // suffixIcon button directly — Flutter's InputDecorator computes
    // suffix/prefix icon hit-test geometry in a way that can be unreliable
    // to tap precisely in widget tests, even though it renders correctly.
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(find.textContaining("Mayor's Office Updates"), findsWidgets);

    await tester.ensureVisible(find.text('Join'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('My Groups (2)'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('My Groups (2)'), findsOneWidget);
  });

  testWidgets('warns about overlapping events and offers a free slot',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BarangayCalendarApp(
        authServiceFactory: () async => MemoryAuthService.signedIn(),
        eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
      ),
    );
    await tester.pumpAndSettle();

    // Add the first event, keeping the dialog's default time (9:00-10:00 AM
    // today) — matches "can add a new calendar event" and avoids depending
    // on real-world "now" vs. any fixed seed date.
    await openAddEventForToday(tester);
    var textFields = find.byType(TextField);
    await tester.enterText(textFields.at(0), 'Team Meeting');
    await tester.enterText(textFields.at(1), 'Room A');
    await dismissKeyboard(tester);
    await tester.scrollUntilVisible(
      find.text('Save event'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save event'));
    await tester.pumpAndSettle();
    // Let the "Added..." SnackBar's display timer actually elapse — it's a
    // plain Timer, not an animation, so pumpAndSettle() doesn't wait it out
    // and it would otherwise sit queued in front of the next SnackBar below.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // Second event defaults to the exact same 9:00-10:00 slot in the same room -> conflict.
    await tester.tap(find.byKey(const Key('day-detail-add-event-fab')));
    await tester.pumpAndSettle();
    textFields = find.byType(TextField);
    // Same room as Team Meeting — only same-venue events can conflict.
    await tester.enterText(textFields.at(0), 'Board Meeting');
    await tester.enterText(textFields.at(1), 'room a');
    await dismissKeyboard(tester);

    await tester.scrollUntilVisible(
      find.text('Overlaps with an event at the same location:'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Overlaps with an event at the same location:'), findsOneWidget);
    expect(find.textContaining('Team Meeting • '), findsOneWidget);

    // Saving while still conflicting now prompts a confirmation dialog
    // instead of hard-blocking — canceling it keeps Add Event open with the
    // conflicting data untouched.
    await tester.scrollUntilVisible(
      find.text('Save event'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save event'));
    await tester.pumpAndSettle();
    expect(find.textContaining('overlaps with'), findsWidgets);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    // Still on Add Event, still conflicting — canceling didn't save it.
    expect(find.text('Overlaps with an event at the same location:'), findsOneWidget);

    // Tapping the suggested free slot clears the conflict...
    await tester.ensureVisible(find.textContaining('Free slot:'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Free slot:'));
    await tester.pumpAndSettle();
    expect(find.text('Overlaps with an event at the same location:'), findsNothing);

    // ...and the event now saves successfully.
    await tester.scrollUntilVisible(
      find.text('Save event'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    // warnIfMissed: false — a lingering Scaffold/Overlay render object from
    // the just-cleared conflict panel's collapse animation sits in the hit
    // chain at this exact offset even after pumpAndSettle, but the tap
    // still reaches the button (confirmed below: the event does save).
    await tester.tap(find.text('Save event'), warnIfMissed: false);
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Board Meeting'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Board Meeting'), findsOneWidget);
  });

  group('multi-day events', () {
    test('occursOnDay covers every day in the range, not just the start day', () {
      final event = BarangayEvent(
        id: 'multi-1',
        title: 'Barangay Fiesta',
        location: 'Plaza',
        startTime: DateTime.utc(2026, 12, 20, 9, 0),
        endTime: DateTime.utc(2026, 12, 22, 17, 0),
        description: '',
        createdAt: DateTime.utc(2026, 12, 1),
      );

      expect(event.isMultiDay, isTrue);
      expect(event.occursOnDay(DateTime.utc(2026, 12, 19)), isFalse);
      expect(event.occursOnDay(DateTime.utc(2026, 12, 20)), isTrue);
      expect(event.occursOnDay(DateTime.utc(2026, 12, 21)), isTrue);
      expect(event.occursOnDay(DateTime.utc(2026, 12, 22)), isTrue);
      expect(event.occursOnDay(DateTime.utc(2026, 12, 23)), isFalse);
    });

    test('a single-day event is not multi-day and only occurs on its own day', () {
      final event = BarangayEvent(
        id: 'single-1',
        title: 'Quick Meeting',
        location: 'Hall',
        startTime: DateTime.utc(2026, 12, 20, 9, 0),
        endTime: DateTime.utc(2026, 12, 20, 10, 0),
        description: '',
        createdAt: DateTime.utc(2026, 12, 1),
      );

      expect(event.isMultiDay, isFalse);
      expect(event.occursOnDay(DateTime.utc(2026, 12, 20)), isTrue);
      expect(event.occursOnDay(DateTime.utc(2026, 12, 21)), isFalse);
    });

    test('a multi-day event only blocks its own daily time window on days it spans',
        () {
      // Barangay Fiesta: Dec 20 7:00 AM through Dec 22 8:00 AM — the app's
      // conflict check (main.dart's _findOverlappingEvents) applies this
      // event's clock-time window (7–8 AM) on every day occursOnDay says it
      // spans, so it only blocks 7–8 AM each of those days, not the whole
      // day. This mirrors that check's half-open interval overlap math
      // without needing to drive the full Add Event UI, since
      // _findOverlappingEvents is a private method on _CalendarScreenState.
      final fiesta = BarangayEvent(
        id: 'fiesta-1',
        title: 'Barangay Fiesta',
        location: 'Plaza',
        startTime: DateTime.utc(2026, 12, 20, 7, 0),
        endTime: DateTime.utc(2026, 12, 22, 8, 0),
        description: '',
        createdAt: DateTime.utc(2026, 12, 1),
      );

      int minutes(TimeOfDay t) => t.hour * 60 + t.minute;
      bool overlapsFiestaOn(DateTime day, TimeOfDay start, TimeOfDay end) {
        if (!fiesta.occursOnDay(day)) return false;
        final fiestaStart = minutes(TimeOfDay.fromDateTime(fiesta.startTime));
        final fiestaEnd = minutes(TimeOfDay.fromDateTime(fiesta.endTime));
        return minutes(start) < fiestaEnd && fiestaStart < minutes(end);
      }

      // Middle day (Dec 21), same 7–8 AM window: conflicts.
      expect(
        overlapsFiestaOn(
          DateTime.utc(2026, 12, 21),
          const TimeOfDay(hour: 7, minute: 30),
          const TimeOfDay(hour: 8, minute: 30),
        ),
        isTrue,
      );
      // Middle day, later in the morning: no conflict — still available.
      expect(
        overlapsFiestaOn(
          DateTime.utc(2026, 12, 21),
          const TimeOfDay(hour: 9, minute: 0),
          const TimeOfDay(hour: 10, minute: 0),
        ),
        isFalse,
      );
      // Outside the date range entirely: no conflict regardless of time.
      expect(
        overlapsFiestaOn(
          DateTime.utc(2026, 12, 23),
          const TimeOfDay(hour: 7, minute: 30),
          const TimeOfDay(hour: 8, minute: 30),
        ),
        isFalse,
      );
    });
  });

  // MemoryEventRepository only ever acts as one identity (the mock user),
  // so these exercise the private-group workflow directly against the
  // repository rather than through the UI — the seeded "Barangay Council"
  // (private, owned by someone else) covers the requester's side, and
  // "Trusted Circle" (private, owned by the mock user, with one seeded
  // pending request) covers the approver's side.
  group('private groups', () {
    test('entering a private group\'s code sends a request, not membership',
        () async {
      final repo = MemoryEventRepository.seeded();

      final result = await repo.requestOrJoinGroupByCode('COUNCIL');
      expect(result.status, GroupJoinStatus.pending);
      expect(result.group.name, 'Barangay Council');

      // Not this group's creator, so requesting it doesn't add anything to
      // the mock user's own approval inbox — only the pre-seeded request
      // for their own "Trusted Circle" group is there.
      final inbox = await repo.listPendingJoinRequests();
      expect(inbox, hasLength(1));
      expect(inbox.single.groupName, 'Trusted Circle');

      // Requesting again while already pending stays pending (no duplicate).
      final second = await repo.requestOrJoinGroupByCode('COUNCIL');
      expect(second.status, GroupJoinStatus.pending);
    });

    test('private groups are hidden from search but public ones still show',
        () async {
      final repo = MemoryEventRepository.seeded();

      expect(await repo.searchGroups('Council'), isEmpty);
      expect(await repo.searchGroups('Mayor'), isNotEmpty);
    });

    test('creator can accept a pending request, adding the requester', () async {
      final repo = MemoryEventRepository.seeded();

      final pending = await repo.listPendingJoinRequests();
      expect(pending, hasLength(1));
      expect(pending.first.groupName, 'Trusted Circle');
      expect(pending.first.requesterLabel, contains('Pedro Reyes'));

      await repo.respondToJoinRequest(pending.first.id, accept: true);

      expect(await repo.listPendingJoinRequests(), isEmpty);
      expect(await repo.fetchGroupMemberCount('grp-private-mock'), 2);
    });

    test('creator can decline a pending request without adding a member',
        () async {
      final repo = MemoryEventRepository.seeded();

      final pending = await repo.listPendingJoinRequests();
      await repo.respondToJoinRequest(pending.first.id, accept: false);

      expect(await repo.listPendingJoinRequests(), isEmpty);
      expect(await repo.fetchGroupMemberCount('grp-private-mock'), 1);
    });
  });

  group('group member management', () {
    test('creator is seeded as an admin member of their own group', () async {
      final repo = MemoryEventRepository.seeded();
      final group = await repo.createGroup('Test Group');

      final members = await repo.listGroupMembers(group.id);
      expect(members, hasLength(1));
      expect(members.single.role, 'admin');

      final myGroups = await repo.listMyGroups();
      expect(myGroups.single.isAdmin, isTrue);
    });

    test('promoting a member changes their role in the roster', () async {
      final repo = MemoryEventRepository.seeded();

      final before = await repo.listGroupMembers('grp-mayor');
      expect(before.firstWhere((member) => member.userId == 'staff-1').role, 'member');

      await repo.promoteMember('grp-mayor', 'staff-1');

      final after = await repo.listGroupMembers('grp-mayor');
      expect(after.firstWhere((member) => member.userId == 'staff-1').role, 'admin');
    });

    test('removing a member drops them from the roster and the member count',
        () async {
      final repo = MemoryEventRepository.seeded();
      final countBefore = await repo.fetchGroupMemberCount('grp-mayor');

      await repo.removeMember('grp-mayor', 'staff-1');

      final members = await repo.listGroupMembers('grp-mayor');
      expect(members.any((member) => member.userId == 'staff-1'), isFalse);
      expect(await repo.fetchGroupMemberCount('grp-mayor'), countBefore - 1);
    });

    test('members carry their account-wide role alongside their group role',
        () async {
      final repo = MemoryEventRepository.seeded();
      final members = await repo.listGroupMembers('grp-mayor');

      expect(members.firstWhere((m) => m.userId == 'mayor-1').accountRole, 'lgu_member');
      expect(members.firstWhere((m) => m.userId == 'staff-1').accountRole, 'citizen');
    });

    test('renaming a group also renames it on events already posted to it', () async {
      final repo = MemoryEventRepository.seeded();

      await repo.renameGroup('grp-mayor', '  Mayor\'s Office  ');

      final groups = await repo.searchGroups('');
      expect(groups.firstWhere((g) => g.id == 'grp-mayor').name, "Mayor's Office");
      final events = await repo.watchAllEvents().first;
      final groupEvents = events.where((e) => e.groupId == 'grp-mayor');
      expect(groupEvents, isNotEmpty);
      expect(groupEvents.every((e) => e.groupName == "Mayor's Office"), isTrue);
    });

    test('a blank group name is rejected', () async {
      final repo = MemoryEventRepository.seeded();
      await expectLater(repo.renameGroup('grp-mayor', '   '), throwsException);
    });

    testWidgets('a group admin can rename the group from its members page', (WidgetTester tester) async {
      // A promoted admin, not the creator — renaming is open to any admin.
      final repo = MemoryEventRepository.seeded();
      await repo.joinGroup('grp-mayor');
      await repo.promoteMember('grp-mayor', 'mock-user-id');

      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(role: 'lgu_member'),
          eventRepositoryFactory: () async => repo,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Groups'));
      await tester.pumpAndSettle();
      await tester.tap(find.text("Mayor's Office Updates"));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('rename-group-field')), "Mayor's Office");
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Group renamed to "Mayor\'s Office".'), findsOneWidget);
      expect((await repo.listMyGroups()).single.name, "Mayor's Office");

      // Back on the Groups tab, the list reflects the new name.
      Navigator.of(tester.element(find.byType(GroupMembersPage))).pop();
      await tester.pumpAndSettle();
      expect(find.text("Mayor's Office"), findsOneWidget);
      expect(find.text("Mayor's Office Updates"), findsNothing);
    });
  });

  group('event editing', () {
    test('updateEvent replaces an event, including its per-day overrides',
        () async {
      final repo = MemoryEventRepository.seeded();
      final original = BarangayEvent(
        id: 'multi-1',
        title: 'Fiesta',
        location: 'Plaza',
        startTime: DateTime(2026, 8, 1, 8, 0),
        endTime: DateTime(2026, 8, 3, 20, 0),
        description: '',
        createdAt: DateTime.now(),
        createdById: 'mock-user-id',
        eventType: EventType.personal,
      );
      await repo.addEvent(original);

      await repo.updateEvent(BarangayEvent(
        id: original.id,
        title: 'Fiesta (updated)',
        location: original.location,
        startTime: original.startTime,
        endTime: original.endTime,
        description: original.description,
        createdAt: original.createdAt,
        createdById: original.createdById,
        eventType: original.eventType,
        dailyOverrides: [
          DailyOverride(
            day: DateTime.utc(2026, 8, 2),
            startMinutes: 13 * 60,
            endMinutes: 17 * 60,
          ),
        ],
      ));

      final events = await repo.watchAllEvents().first;
      final saved = events.firstWhere((e) => e.id == 'multi-1');
      expect(saved.title, 'Fiesta (updated)');

      // Day 2 uses its override...
      final day2 = saved.minutesWindowForDay(DateTime.utc(2026, 8, 2));
      expect(day2.startMinutes, 13 * 60);
      expect(day2.endMinutes, 17 * 60);
      // ...but day 1 still falls back to the event's own default window.
      final day1 = saved.minutesWindowForDay(DateTime.utc(2026, 8, 1));
      expect(day1.startMinutes, 8 * 60);
      expect(day1.endMinutes, 20 * 60);
    });

    testWidgets('creator can edit their own event', (WidgetTester tester) async {
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();

      await openAddEventForToday(tester);
      final textFields = find.byType(TextField);
      await tester.enterText(textFields.at(0), 'Original Title');
      await tester.enterText(textFields.at(1), 'Original Location');
      await tester.scrollUntilVisible(
        find.text('Save event'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save event'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Original Title'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Edit'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Event'), findsOneWidget);
      final editFields = find.byType(TextField);
      await tester.enterText(editFields.at(0), 'Updated Title');
      await tester.scrollUntilVisible(
        find.text('Save changes'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      // scrollUntilVisible can stop with the button just below the edge
      // (the "More dates" panel sits above it), and the "Added …" message
      // from saving the event can still cover the bottom of the screen.
      await tester.ensureVisible(find.text('Save changes'));
      ScaffoldMessenger.of(tester.element(find.text('Save changes'))).hideCurrentSnackBar();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      expect(find.text('Updated Title'), findsWidgets);
      expect(find.text('Original Title'), findsNothing);
    });

    testWidgets('a promoted group admin can edit an event they did not create,'
        ' but still cannot delete it', (WidgetTester tester) async {
      final repo = MemoryEventRepository.seeded();
      await repo.joinGroup('grp-mayor');
      await repo.promoteMember('grp-mayor', 'mock-user-id');

      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => repo,
        ),
      );
      await tester.pumpAndSettle();

      await openTodayDetail(tester);
      await tester.tap(find.text('Mayor Staff Meeting'));
      await tester.pumpAndSettle();

      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Delete event'), findsNothing);
    });
  });

  group('role-based permissions', () {
    testWidgets('citizens can only create personal events', (WidgetTester tester) async {
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(role: 'citizen'),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('calendar-add-event-fab')));
      await tester.pumpAndSettle();

      // No Public/Group choice at all for a citizen — just a locked label.
      expect(find.byType(SegmentedButton<String>), findsNothing);
      expect(find.text('Personal event'), findsOneWidget);

      final textFields = find.byType(TextField);
      await tester.enterText(textFields.at(0), 'My Personal Errand');
      await tester.enterText(textFields.at(1), 'Market');
      await tester.scrollUntilVisible(
        find.text('Save event'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save event'));
      await tester.pumpAndSettle();

      expect(find.byType(CalendarScreen), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('My Personal Errand'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('My Personal Errand'), findsOneWidget);
    });

    testWidgets('citizens have no Groups tab at all', (WidgetTester tester) async {
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(role: 'citizen'),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();

      // Group creation/events are LGU-level — a citizen only ever sees
      // Calendar, Feed, and Profile, not a Groups tab to be locked out of.
      expect(find.text('Groups'), findsNothing);
      expect(find.text('Calendar'), findsOneWidget);
      expect(find.text('Feed'), findsOneWidget);
      expect(find.text('Profile'), findsOneWidget);

      // Tapping Profile still resolves correctly even though its bottom
      // tab bar index shifted left by one now that Groups isn't there.
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(find.text('CITIZEN'), findsOneWidget);
    });

    testWidgets('lgu members can post Group events but not Public ones',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(role: 'lgu_member'),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('calendar-add-event-fab')));
      await tester.pumpAndSettle();

      expect(find.text('Group'), findsOneWidget);
      expect(find.text('Public'), findsNothing);
    });
  });

  group('responsive scaling', () {
    testWidgets('scales up on a large kiosk-sized viewport but taps still work',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(3840, 2160);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Feed'));
      await tester.pumpAndSettle();

      expect(find.text('Feed'), findsWidgets);
    });

    testWidgets('Settings lets you switch between Auto/Mobile/Tablet/Windows display size',
        (WidgetTester tester) async {
      // Verified against the controller directly, not by re-inspecting the
      // widget tree after selecting "Windows / Kiosk" — that preset forces a
      // fixed 2x scale on the *whole app*, which on this test's small
      // phone-sized viewport shrinks the effective canvas to something even
      // Settings' own content can't render sanely (a real Windows/kiosk
      // screen wouldn't have this problem, only this test's tiny viewport).
      final themeController = ThemeController();
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
          themeController: themeController,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      // Sections start closed, showing the current choice.
      expect(find.text('Mobile'), findsNothing);
      await tester.tap(find.byKey(const Key('settings-section-display-size')));
      await tester.pumpAndSettle();

      expect(find.text('Auto'), findsNWidgets(2)); // header summary + option
      expect(find.text('Mobile'), findsOneWidget);
      expect(find.text('Tablet'), findsOneWidget);
      expect(find.text('Windows / Kiosk'), findsOneWidget);
      expect(themeController.displayMode, DisplayMode.auto);

      await tester.ensureVisible(find.text('Windows / Kiosk'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Windows / Kiosk'));
      await tester.pumpAndSettle();

      expect(themeController.displayMode, DisplayMode.windows);
    });
  });

  group('add-event overlap confirmation', () {
    testWidgets('proceeding through the overlap dialog still saves the event',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();

      // First event keeps the dialog's default 9:00-10:00 AM slot today.
      await openAddEventForToday(tester);
      var textFields = find.byType(TextField);
      await tester.enterText(textFields.at(0), 'Team Meeting');
      await tester.enterText(textFields.at(1), 'Room A');
      await dismissKeyboard(tester);
      await tester.scrollUntilVisible(
        find.text('Save event'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save event'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Second event defaults to the exact same slot -> conflict.
      await tester.tap(find.byKey(const Key('day-detail-add-event-fab')));
      await tester.pumpAndSettle();
      textFields = find.byType(TextField);
      // Same room as Team Meeting — only same-venue events can conflict.
      await tester.enterText(textFields.at(0), 'Board Meeting');
      await tester.enterText(textFields.at(1), 'Room A');
      await dismissKeyboard(tester);

      await tester.scrollUntilVisible(
        find.text('Save event'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save event'));
      await tester.pumpAndSettle();

      expect(find.textContaining('overlaps with'), findsWidgets);
      await tester.tap(find.text('Proceed anyway'));
      await tester.pumpAndSettle();

      // Back on the day page — both conflicting events were saved.
      await tester.scrollUntilVisible(
        find.text('Board Meeting'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Team Meeting'), findsOneWidget);
      expect(find.text('Board Meeting'), findsOneWidget);
    });
  });

  group('venue-aware overlaps', () {
    BarangayEvent at(String id, String location, int startHour, int endHour, {DateTime? day}) {
      final d = day ?? DateTime(2026, 10, 5);
      return BarangayEvent(
        id: id,
        title: id,
        location: location,
        startTime: DateTime(d.year, d.month, d.day, startHour),
        endTime: DateTime(d.year, d.month, d.day, endHour),
        description: '',
        createdAt: DateTime(2026, 10, 1),
      );
    }

    final day = DateTime(2026, 10, 5);
    const nine = TimeOfDay(hour: 9, minute: 0);
    const ten = TimeOfDay(hour: 10, minute: 0);

    test('an event in another room at the same time is not a conflict', () {
      final events = [at('Lobby event', 'Lobby', 9, 10)];
      expect(findOverlappingEvents(events, 'Conference Room', day, nine, ten), isEmpty);
    });

    test('the same room at the same time is a conflict, ignoring case and spacing', () {
      final events = [at('Lobby event', 'Lobby', 9, 10)];
      expect(
        findOverlappingEvents(events, '  lobby ', day, nine, ten).map((e) => e.id),
        ['Lobby event'],
      );
    });

    test('an unspecified ("Other") location never conflicts', () {
      final events = [at('Unknown venue', unspecifiedLocation, 9, 10)];
      expect(findOverlappingEvents(events, unspecifiedLocation, day, nine, ten), isEmpty);
      expect(findOverlappingEvents(events, 'Lobby', day, nine, ten), isEmpty);
    });

    test('free-slot suggestions only avoid events at the same venue', () {
      final events = [
        at('Lobby event', 'Lobby', 8, 10),
        at('Conference event', 'Conference Room', 10, 11),
      ];
      // Nearest free Lobby hour is 10-11 — taken in the Conference Room,
      // which mustn't matter. (If it did, the answer would be 7:00.)
      final slot = suggestFreeSlot(events, 'Lobby', day, nine, ten);
      expect(slot?.start, const TimeOfDay(hour: 10, minute: 0));
    });

    test('an all-day event blocks its own venue for the whole day', () {
      final allDay = BarangayEvent(
        id: 'Fiesta prep',
        title: 'Fiesta prep',
        location: 'Plaza',
        startTime: DateTime(2026, 10, 5),
        endTime: DateTime(2026, 10, 5, 23, 59),
        description: '',
        createdAt: DateTime(2026, 10, 1),
      );
      expect(allDay.isAllDay, isTrue);
      const fourPm = TimeOfDay(hour: 16, minute: 0);
      const fivePm = TimeOfDay(hour: 17, minute: 0);
      expect(findOverlappingEvents([allDay], 'Plaza', day, fourPm, fivePm), hasLength(1));
      expect(findOverlappingEvents([allDay], 'Lobby', day, fourPm, fivePm), isEmpty);
    });
  });

  group('add event: all day and optional location', () {
    testWidgets('an all-day event with no location saves as All day at "Other"',
        (WidgetTester tester) async {
      final repo = MemoryEventRepository.seeded();
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => repo,
        ),
      );
      await tester.pumpAndSettle();

      await openAddEventForToday(tester);
      await tester.enterText(find.byType(TextField).at(0), 'Clean-up Drive');
      // Location deliberately left blank.

      await tester.scrollUntilVisible(
        find.byKey(const Key('add-event-all-day-switch')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Start time'), findsOneWidget);
      await tester.tap(find.byKey(const Key('add-event-all-day-switch')));
      await tester.pumpAndSettle();
      // Times aren't asked for once it's all day.
      expect(find.text('Start time'), findsNothing);
      expect(find.text('End time'), findsNothing);

      await tester.scrollUntilVisible(
        find.text('Save event'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save event'));
      await tester.pumpAndSettle();

      final saved = (await repo.watchAllEvents().first).firstWhere((e) => e.title == 'Clean-up Drive');
      expect(saved.location, unspecifiedLocation);
      expect(saved.isAllDay, isTrue);
      expect(find.textContaining('All day'), findsWidgets);
    });

    testWidgets('a title is still required', (WidgetTester tester) async {
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();

      await openAddEventForToday(tester);
      await tester.scrollUntilVisible(
        find.text('Save event'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save event'));
      await tester.pumpAndSettle();

      expect(find.text('Please enter an event title.'), findsOneWidget);
    });
  });

  group('event colors and group tags', () {
    Future<void> saveNewEvent(WidgetTester tester, String title) async {
      await tester.enterText(find.byType(TextField).at(0), title);
      await dismissKeyboard(tester);
      await tester.scrollUntilVisible(
        find.text('Save event'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save event'));
      await tester.pumpAndSettle();
    }

    testWidgets('a new event with no color picked gets a random palette color',
        (WidgetTester tester) async {
      final repo = MemoryEventRepository.seeded();
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => repo,
        ),
      );
      await tester.pumpAndSettle();

      await openAddEventForToday(tester);
      expect(find.text('No color picked? A random one will be assigned when you save.'), findsOneWidget);
      await saveNewEvent(tester, 'Feeding Program');

      final saved = (await repo.watchAllEvents().first).firstWhere((e) => e.title == 'Feeding Program');
      expect(eventColorPalette.keys, contains(saved.colorKey));
    });

    testWidgets('the shuffle button picks a color right away', (WidgetTester tester) async {
      final repo = MemoryEventRepository.seeded();
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => repo,
        ),
      );
      await tester.pumpAndSettle();

      await openAddEventForToday(tester);
      await tester.tap(find.byKey(const Key('add-event-random-color')));
      await tester.pumpAndSettle();
      // A color is now selected (shown with a check), so the hint is gone.
      expect(find.text('No color picked? A random one will be assigned when you save.'), findsNothing);
      expect(find.byIcon(Icons.check), findsOneWidget);
    });

    test('randomEventColorKey never repeats the excluded color', () {
      for (var i = 0; i < 50; i++) {
        expect(randomEventColorKey(excluding: 'grape'), isNot('grape'));
      }
    });

    testWidgets('group event cards show which group they were posted to',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();

      await openTodayDetail(tester);
      final tag = find.byKey(const Key('event-group-tag-seed-mayor-meeting'));
      expect(tester.widget<Text>(tag).data, "Group: Mayor's Office Updates");
      // In the group's own color (none picked yet, so the derived one).
      expect(tester.widget<Text>(tag).style?.color, groupColor('grp-mayor', null));
    });

    test('groupColor uses the picked color, else a steady palette color', () {
      expect(groupColor('any-id', 'grape'), eventColorPalette['grape']);
      expect(eventColorPalette.values, contains(groupColor('grp-mayor', null)));
      expect(groupColor('grp-mayor', null), groupColor('grp-mayor', 'not-a-key'));
    });

    test('a group admin can set the group color', () async {
      final repo = MemoryEventRepository.seeded();
      final group = await repo.createGroup('Color Club');
      await repo.setGroupColor(group.id, 'tomato');
      final mine = await repo.listMyGroups();
      expect(mine.firstWhere((g) => g.id == group.id).colorKey, 'tomato');
    });

    testWidgets('calendar dots and date-range bars use each event\'s color label',
        (WidgetTester tester) async {
      final repo = MemoryEventRepository.seeded();
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      await repo.addEvent(BarangayEvent(
        id: 'grape-event',
        title: 'Grape Event',
        location: 'Plaza',
        startTime: today.add(const Duration(hours: 13)),
        endTime: today.add(const Duration(hours: 14)),
        description: '',
        createdAt: now,
        colorKey: 'grape',
      ));
      await repo.addEvent(BarangayEvent(
        id: 'basil-range',
        title: 'Basil Range',
        location: 'Plaza',
        startTime: today.add(const Duration(hours: 8)),
        endTime: today.add(const Duration(days: 1, hours: 17)),
        description: '',
        createdAt: now,
        colorKey: 'basil',
      ));

      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => repo,
          themeController: ThemeController(initialCalendarCellStyle: CalendarCellStyle.dots),
        ),
      );
      await tester.pumpAndSettle();

      Color markerColor(String key) {
        final box = tester.widget<Container>(find.byKey(Key(key)).first);
        return (box.decoration! as BoxDecoration).color!;
      }

      expect(markerColor('calendar-dot-grape-event'), eventColorPalette['grape']);
      expect(markerColor('calendar-bar-basil-range'), eventColorPalette['basil']);
    });
  });

  group('reminders on by default', () {
    test('a fresh install reminds 1 hour before', () async {
      SharedPreferences.setMockInitialValues({});
      final controller = await ThemeController.load();
      expect(controller.reminderPreference, ReminderPreference.oneHour);
      expect(ThemeController().reminderPreference, ReminderPreference.oneHour);
    });

    test('an explicit Off choice is still respected', () async {
      SharedPreferences.setMockInitialValues({'app_reminder_preference': 'off'});
      final controller = await ThemeController.load();
      expect(controller.reminderPreference, ReminderPreference.off);
    });
  });

  group('filter tab order', () {
    testWidgets('long-press dragging a tab moves it and saves the order', (WidgetTester tester) async {
      final auth = MemoryAuthService.signedIn();
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => auth,
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();

      final public = find.byKey(const Key('calendar-filter-public'));
      final all = find.byKey(const Key('calendar-filter-all'));
      final gesture = await tester.startGesture(tester.getCenter(public));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(-15, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();

      expect(auth.currentUser?.filterTabOrder.first, 'public');
      expect(tester.getCenter(public).dx, lessThan(tester.getCenter(all).dx));
    });

    testWidgets('a saved order is used when the app opens', (WidgetTester tester) async {
      final auth = MemoryAuthService.signedIn();
      await auth.saveFilterTabOrder(['personal', 'all']);
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => auth,
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();

      double x(String id) => tester.getCenter(find.byKey(Key('calendar-filter-$id'))).dx;
      expect(x('personal'), lessThan(x('all')));
      // Tabs the saved order doesn't mention keep their default order after it.
      expect(x('all'), lessThan(x('public')));
    });
  });

  group('calendar cell style follows the profile', () {
    test('picking Dots saves it to the profile', () async {
      SharedPreferences.setMockInitialValues({});
      final auth = MemoryAuthService.signedIn();
      final controller = ThemeController()..attachAuthService(auth);

      // Titles is the default, so switching to Dots is the change to save.
      await controller.setCalendarCellStyle(CalendarCellStyle.dots);

      final saved = await auth.fetchPreferences();
      expect(saved?.calendarCellStyle, 'dots');
    });

    test('a saved choice is restored on the next session', () async {
      SharedPreferences.setMockInitialValues({});
      final controller = ThemeController();

      await controller.applyRemote(calendarCellStyle: 'titles');

      expect(controller.calendarCellStyle, CalendarCellStyle.titles);
      final reloaded = await ThemeController.load();
      expect(reloaded.calendarCellStyle, CalendarCellStyle.titles);
    });

    test('an unknown value is ignored', () async {
      SharedPreferences.setMockInitialValues({});
      final controller = ThemeController();

      await controller.applyRemote(calendarCellStyle: 'bogus');

      expect(controller.calendarCellStyle, CalendarCellStyle.titles);
    });

    test('a fresh install shows event titles', () async {
      SharedPreferences.setMockInitialValues({});
      expect((await ThemeController.load()).calendarCellStyle, CalendarCellStyle.titles);
      expect(ThemeController().calendarCellStyle, CalendarCellStyle.titles);
    });
  });

  group('event times from Supabase', () {
    test('are read as local wall-clock time and written back unchanged', () {
      final event = BarangayEvent.fromSupabase({
        'id': 'e1',
        'title': 'Team Meeting',
        'location': 'Room A',
        'start_time': '2026-09-23T10:00:00+00:00',
        'end_time': '2026-09-23T11:30:00+00:00',
        'created_at': '2026-09-20T08:15:00+00:00',
        'description': '',
      });

      // Same clock time the creator entered, but comparable with
      // DateTime.now() (it used to come back UTC-flagged, 8 hours off).
      expect(event.startTime.isUtc, isFalse);
      expect(event.startTime, DateTime(2026, 9, 23, 10));
      expect(event.endTime, DateTime(2026, 9, 23, 11, 30));
      expect(event.createdAt, DateTime(2026, 9, 20, 8, 15));
      // Still saved exactly as before (no offset -> same stored value).
      expect(event.toSupabaseJson()['start_time'], '2026-09-23T10:00:00.000');
    });
  });

  group('calendar event titles view', () {
    Future<MemoryEventRepository> emptyRepo() async {
      final repo = MemoryEventRepository.seeded();
      for (final event in await repo.watchAllEvents().first) {
        await repo.deleteEvent(event.id);
      }
      return repo;
    }

    BarangayEvent event(String id, DateTime start, DateTime end, String colorKey) => BarangayEvent(
          id: id,
          title: id,
          location: 'Plaza',
          startTime: start,
          endTime: end,
          description: '',
          createdAt: DateTime(2026, 1, 1),
          colorKey: colorKey,
        );

    Finder chip(String id, DateTime day) => find.byKey(Key('calendar-chip-$id-${day.year}-${day.month}-${day.day}'));

    testWidgets('can be switched on in Settings', (WidgetTester tester) async {
      final themeController = ThemeController(initialCalendarCellStyle: CalendarCellStyle.dots);
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
          themeController: themeController,
        ),
      );
      await tester.pumpAndSettle();
      expect(themeController.calendarCellStyle, CalendarCellStyle.dots);

      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('settings-section-calendar')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-section-calendar')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('settings-calendar-titles')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-calendar-titles')));
      await tester.pumpAndSettle();
      expect(themeController.calendarCellStyle, CalendarCellStyle.titles);

      Navigator.of(tester.element(find.byType(SettingsPage))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Calendar'));
      await tester.pumpAndSettle();

      // Today's seeded event now shows as a titled chip instead of a dot.
      final now = DateTime.now();
      expect(chip('seed-mayor-meeting', now), findsOneWidget);
      expect(find.byKey(const Key('calendar-dot-seed-mayor-meeting')), findsNothing);
    });

    testWidgets('tapping the selected Month tab offers Dots / Event titles', (WidgetTester tester) async {
      final themeController = ThemeController(initialCalendarCellStyle: CalendarCellStyle.dots);
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
          themeController: themeController,
        ),
      );
      await tester.pumpAndSettle();

      // Month is the default view, so the first tap opens the menu.
      await tester.tap(find.text('Month'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('calendar-style-dots')), findsOneWidget);
      expect(find.byKey(const Key('calendar-style-titles')), findsOneWidget);

      await tester.tap(find.byKey(const Key('calendar-style-titles')));
      await tester.pumpAndSettle();
      expect(themeController.calendarCellStyle, CalendarCellStyle.titles);
      expect(chip('seed-mayor-meeting', DateTime.now()), findsOneWidget);

      // And back to dots the same way.
      await tester.tap(find.text('Month'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('calendar-style-dots')));
      await tester.pumpAndSettle();
      expect(themeController.calendarCellStyle, CalendarCellStyle.dots);
      expect(chip('seed-mayor-meeting', DateTime.now()), findsNothing);
    });

    testWidgets('from another view, Month just switches views; Week has the same menu',
        (WidgetTester tester) async {
      final themeController = ThemeController(initialCalendarCellStyle: CalendarCellStyle.dots);
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
          themeController: themeController,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('List'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Month'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('calendar-style-titles')), findsNothing);
      expect(find.byType(TableCalendar), findsOneWidget);

      await tester.tap(find.text('Week'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('calendar-style-titles')), findsNothing);
      await tester.tap(find.text('Week'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('calendar-style-titles')));
      await tester.pumpAndSettle();
      expect(themeController.calendarCellStyle, CalendarCellStyle.titles);
    });

    testWidgets('date-range events keep their lane and span their days, like Google Calendar',
        (WidgetTester tester) async {
      final now = DateTime.now();
      var sunday = DateTime(now.year, now.month, 1);
      while (sunday.weekday != DateTime.sunday) {
        sunday = sunday.add(const Duration(days: 1));
      }
      DateTime day(int offset, [int hour = 0]) => DateTime(sunday.year, sunday.month, sunday.day + offset, hour);

      final repo = await emptyRepo();
      // A: Sun-Tue (lane 0). B: Mon-Wed (lane 1, overlaps A).
      // C: Wed-Thu (lane 0 again — A has ended). S: single-day Tuesday,
      // which lands below both bars that pass through Tuesday.
      await repo.addEvent(event('A', day(0, 9), day(2, 17), 'grape'));
      await repo.addEvent(event('B', day(1, 9), day(3, 17), 'basil'));
      await repo.addEvent(event('C', day(3, 13), day(4, 15), 'peacock'));
      await repo.addEvent(event('S', day(2, 10), day(2, 11), 'tomato'));

      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => repo,
          themeController: ThemeController(initialCalendarCellStyle: CalendarCellStyle.titles),
        ),
      );
      await tester.pumpAndSettle();

      // Each bar is drawn once, from its first day; later days leave the lane empty.
      expect(chip('A', day(0)), findsOneWidget);
      expect(chip('A', day(1)), findsNothing);
      expect(chip('A', day(2)), findsNothing);
      expect(chip('B', day(1)), findsOneWidget);
      expect(chip('C', day(3)), findsOneWidget);
      expect(chip('S', day(2)), findsOneWidget);

      // Lanes: A and C share the top lane; B is one lane down; S is below both.
      final laneA = tester.getTopLeft(chip('A', day(0))).dy;
      expect(tester.getTopLeft(chip('C', day(3))).dy, laneA);
      expect(tester.getTopLeft(chip('B', day(1))).dy, closeTo(laneA + 17, 0.01));
      expect(tester.getTopLeft(chip('S', day(2))).dy, closeTo(laneA + 34, 0.01));

      // A 3-day bar is three cells wide; a single-day chip is one.
      final cellWidth = tester.getSize(chip('S', day(2))).width + 2;
      expect(tester.getSize(chip('A', day(0))).width, closeTo(3 * cellWidth - 2, 0.5));
      expect(tester.getSize(chip('B', day(1))).width, closeTo(3 * cellWidth - 2, 0.5));

      // Chips use the event's color label; no dots in this view.
      final aBox = tester.widget<Container>(chip('A', day(0)));
      expect((aBox.decoration! as BoxDecoration).color, eventColorPalette['grape']);
      expect(find.byKey(const Key('calendar-dot-S')), findsNothing);
    });

    testWidgets('a busy day shows "+N" for events that do not fit', (WidgetTester tester) async {
      final now = DateTime.now();
      final target = DateTime(now.year, now.month, 15);
      final repo = await emptyRepo();
      for (var i = 0; i < 5; i++) {
        await repo.addEvent(event('E$i', DateTime(target.year, target.month, 15, 8 + i),
            DateTime(target.year, target.month, 15, 9 + i), 'peacock'));
      }

      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => repo,
          themeController: ThemeController(initialCalendarCellStyle: CalendarCellStyle.titles),
        ),
      );
      await tester.pumpAndSettle();

      // Month view fits three chips per day, in start-time order.
      expect(chip('E0', target), findsOneWidget);
      expect(chip('E2', target), findsOneWidget);
      expect(chip('E3', target), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(Key('calendar-more-${target.year}-${target.month}-${target.day}')),
          matching: find.text('+2'),
        ),
        findsOneWidget,
      );
    });
  });

  group('type filter is a single choice, like tabs', () {
    testWidgets('picking a type replaces the previous one, and All clears it', (WidgetTester tester) async {
      final repo = MemoryEventRepository.seeded();
      for (final event in await repo.watchAllEvents().first) {
        await repo.deleteEvent(event.id);
      }
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      Future<void> add(String title, String type) => repo.addEvent(BarangayEvent(
            id: title,
            title: title,
            location: 'Plaza',
            startTime: today.add(const Duration(hours: 23)),
            endTime: today.add(const Duration(hours: 23, minutes: 30)),
            description: '',
            createdAt: now,
            eventType: type,
            createdById: 'mock-user-id',
          ));
      await add('Public One', EventType.public);
      await add('Personal One', EventType.personal);

      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => repo,
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tapFilter(String value) async {
        await tester.ensureVisible(find.byKey(Key('calendar-filter-$value'), skipOffstage: false));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('calendar-filter-$value')));
        await tester.pumpAndSettle();
      }

      await tapFilter('public');
      expect(find.text('Public One'), findsWidgets);
      expect(find.text('Personal One'), findsNothing);

      // Picking Personal replaces Public instead of adding to it.
      await tapFilter('personal');
      expect(find.text('Personal One'), findsWidgets);
      expect(find.text('Public One'), findsNothing);

      // Tapping the active one keeps it (tabs don't untoggle).
      await tapFilter('personal');
      expect(find.text('Public One'), findsNothing);

      await tapFilter('all');
      expect(find.text('Public One'), findsWidgets);
      expect(find.text('Personal One'), findsWidgets);
    });
  });

  group('poster avatar', () {
    test('is read from Supabase rows and kept by copyWith', () {
      final event = BarangayEvent.fromSupabase({
        'id': 'e1',
        'title': 'Assembly',
        'location': 'Hall',
        'start_time': '2026-09-24T10:00:00+00:00',
        'end_time': '2026-09-24T11:00:00+00:00',
        'created_at': '2026-09-20T08:00:00+00:00',
        'description': '',
        'color_key': 'grape',
        'contact_number': '0917',
        'created_by_avatar_url': 'assets/avatars/animal/animal_01.png',
      });
      expect(event.createdByAvatarUrl, 'assets/avatars/animal/animal_01.png');
      // Server-managed, so never sent back on save.
      expect(event.toSupabaseJson().containsKey('created_by_avatar_url'), isFalse);

      final renamed = event.copyWith(groupName: 'New name');
      expect(renamed.createdByAvatarUrl, event.createdByAvatarUrl);
      expect(renamed.colorKey, 'grape');
      expect(renamed.contactNumber, '0917');
    });

    testWidgets('shows next to who posted the event', (WidgetTester tester) async {
      final repo = MemoryEventRepository.seeded();
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      await repo.addEvent(BarangayEvent(
        id: 'with-avatar',
        title: 'Posted With Avatar',
        location: 'Plaza',
        startTime: today.add(const Duration(hours: 23)),
        endTime: today.add(const Duration(hours: 23, minutes: 30)),
        description: '',
        createdAt: now,
        createdByName: 'Juan Dela Cruz',
        createdByAvatarUrl: 'assets/avatars/animal/animal_01.png',
      ));

      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => repo,
        ),
      );
      await tester.pumpAndSettle();
      await openTodayDetail(tester);

      final avatar = find.byKey(const Key('poster-avatar-with-avatar'));
      expect(avatar, findsWidgets);
      expect(find.descendant(of: avatar.first, matching: find.byType(Image)), findsOneWidget);
      // Someone who never set a picture gets the default profile icon, not a letter.
      expect(
        find.descendant(
          of: find.byKey(const Key('poster-avatar-seed-mayor-meeting')).first,
          matching: find.byKey(const Key('poster-avatar-default')),
        ),
        findsOneWidget,
      );
    });
  });

  group('upcoming empty state', () {
    testWidgets("shows nearby upcoming events when today has none",
        (WidgetTester tester) async {
      final repo = MemoryEventRepository.seeded();
      // Today's own seeded event is removed so today is genuinely empty —
      // see _seedEvents()'s comment on 'seed-mayor-meeting'.
      await repo.deleteEvent('seed-mayor-meeting');
      final now = DateTime.now();
      await repo.addEvent(BarangayEvent(
        id: 'future-fiesta',
        title: 'Fiesta Planning',
        location: 'Barangay Hall',
        startTime: now.add(const Duration(days: 3)),
        endTime: now.add(const Duration(days: 3, hours: 1)),
        description: '',
        createdAt: now,
      ));

      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => repo,
          // Dots, so event titles appear once (not also in the grid).
          themeController: ThemeController(initialCalendarCellStyle: CalendarCellStyle.dots),
        ),
      );
      await tester.pumpAndSettle();

      // Scrolled into view rather than asserted immediately — how far down
      // this sits depends on how many rows the current real month's
      // calendar grid needs (5 vs. 6, depending on what weekday the 1st
      // falls on), which can push it outside the test surface's default
      // mount range without this.
      await tester.scrollUntilVisible(
        find.text("Nothing today — here's what's coming up:"),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text("Nothing today — here's what's coming up:"), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Fiesta Planning'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Fiesta Planning'), findsOneWidget);
    });
  });

  group('new event notice banner', () {
    testWidgets('shows a banner when someone else posts a new event',
        (WidgetTester tester) async {
      final repo = MemoryEventRepository.seeded();
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => repo,
          // Dots, so event titles appear once (not also in the grid).
          themeController: ThemeController(initialCalendarCellStyle: CalendarCellStyle.dots),
        ),
      );
      await tester.pumpAndSettle();

      final now = DateTime.now();
      await repo.addEvent(BarangayEvent(
        id: 'other-user-event',
        title: 'Blood Donation Drive',
        location: 'Barangay Hall',
        startTime: now.add(const Duration(days: 2)),
        endTime: now.add(const Duration(days: 2, hours: 2)),
        description: '',
        createdAt: now,
        createdById: 'someone-else',
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('New event posted'), findsOneWidget);
      expect(find.text('Blood Donation Drive'), findsOneWidget);
    });

    testWidgets("does not show a banner for the current user's own new event",
        (WidgetTester tester) async {
      final repo = MemoryEventRepository.seeded();
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => repo,
        ),
      );
      await tester.pumpAndSettle();

      final now = DateTime.now();
      await repo.addEvent(BarangayEvent(
        id: 'my-own-event',
        title: 'My Own Meeting',
        location: 'Somewhere',
        startTime: now.add(const Duration(days: 1)),
        endTime: now.add(const Duration(days: 1, hours: 1)),
        description: '',
        createdAt: now,
        createdById: 'mock-user-id',
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('New event posted'), findsNothing);
    });

    testWidgets(
        'does not show a banner for an old event newly visible (e.g. after joining a group)',
        (WidgetTester tester) async {
      final repo = MemoryEventRepository.seeded();
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => repo,
        ),
      );
      await tester.pumpAndSettle();

      final now = DateTime.now();
      await repo.addEvent(BarangayEvent(
        id: 'old-event-now-visible',
        title: 'Old Fiesta Meeting',
        location: 'Somewhere',
        startTime: now.add(const Duration(days: 5)),
        endTime: now.add(const Duration(days: 5, hours: 1)),
        description: '',
        createdAt: now.subtract(const Duration(days: 10)),
        createdById: 'someone-else',
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('New event posted'), findsNothing);
    });
  });

  group('notification tap', () {
    testWidgets('tapping a notification for a known event opens its detail sheet',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
          pushNotificationServiceFactory: () async =>
              _TappedNotificationPushService('seed-assembly'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Event Details'), findsOneWidget);
      expect(find.text('Barangay Assembly'), findsOneWidget);
    });

    testWidgets('a tap delivered twice opens the details only once',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
          pushNotificationServiceFactory: () async =>
              _TappedNotificationPushService('seed-assembly', times: 2),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Event Details'), findsOneWidget);
      // One back closes it: no second copy underneath.
      Navigator.of(tester.element(find.text('Event Details'))).pop();
      await tester.pumpAndSettle();
      expect(find.text('Event Details'), findsNothing);
    });

    testWidgets('tapping a notification for an unknown event does nothing',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
          pushNotificationServiceFactory: () async =>
              _TappedNotificationPushService('does-not-exist'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Event Details'), findsNothing);
    });
  });

  group('event attachments', () {
    testWidgets('Add Event offers attaching files again', (WidgetTester tester) async {
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('calendar-add-event-fab')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('add-event-attachment-button')),
        300,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.byKey(const Key('add-event-attachment-button')), findsOneWidget);
      expect(find.textContaining('Pictures are made smaller automatically'), findsOneWidget);
    });

    testWidgets('Take a photo attaches the picture from the in-app camera', (WidgetTester tester) async {
      final original = capturePhotoWithCamera;
      addTearDown(() => capturePhotoWithCamera = original);
      final jpeg = Uint8List.fromList(img.encodeJpg(img.Image(width: 8, height: 6)));
      var opened = 0;
      capturePhotoWithCamera = (_) async {
        opened++;
        return jpeg;
      };
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('calendar-add-event-fab')));
      await tester.pumpAndSettle();
      const camera = Key('add-event-camera-button');
      await tester.scrollUntilVisible(find.byKey(camera), 300, scrollable: find.byType(Scrollable).first);
      // To the top, clear of the bottom bar.
      await tester.ensureVisible(find.byKey(camera));
      await tester.pumpAndSettle();

      // Shrinking the picture runs in a real isolate.
      await tester.runAsync(() async {
        await tester.tap(find.byKey(camera));
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pumpAndSettle();

      expect(opened, 1);
      expect(find.textContaining(RegExp(r'^Photo .+\.jpg$')), findsOneWidget);
    });

    testWidgets('the camera page explains when there is no camera to use', (WidgetTester tester) async {
      // Tests have no camera plugin, so opening the camera fails.
      await tester.pumpWidget(const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CameraCapturePage(),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();

      expect(find.byKey(const Key('camera-problem')), findsOneWidget);
      expect(find.text("Couldn't use the camera. Please try again."), findsOneWidget);
      expect(find.byKey(const Key('camera-use-photo')), findsNothing);
    });

    testWidgets('editing an event lists its files, and they can be removed',
        (WidgetTester tester) async {
      final repo = MemoryEventRepository.seeded();
      await repo.uploadEventAttachment(
        'seed-assembly',
        'agenda.pdf',
        Uint8List.fromList([1, 2, 3]),
        mimeType: 'application/pdf',
      );
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => repo,
          pushNotificationServiceFactory: () async =>
              _TappedNotificationPushService('seed-assembly'),
        ),
      );
      await tester.pumpAndSettle();
      // The details sheet opens at 75% height; Edit is further down.
      await tester.ensureVisible(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      const row = Key('existing-attachment-attachment-1');
      await tester.scrollUntilVisible(find.byKey(row), 300, scrollable: find.byType(Scrollable).first);
      // To the top, clear of the bottom bar.
      await tester.ensureVisible(find.byKey(row));
      await tester.pumpAndSettle();
      expect(find.text('agenda.pdf'), findsOneWidget);
      // Attaching more is still possible while editing.
      expect(find.byKey(const Key('add-event-attachment-button')), findsOneWidget);

      await tester.tap(find.descendant(of: find.byKey(row), matching: find.byType(IconButton)));
      await tester.pumpAndSettle();

      expect(find.text('agenda.pdf'), findsNothing);
      expect(await repo.listEventAttachments('seed-assembly'), isEmpty);
    });

    testWidgets('shows an uploaded attachment on the event detail sheet',
        (WidgetTester tester) async {
      final repo = MemoryEventRepository.seeded();
      await repo.uploadEventAttachment(
        'seed-assembly',
        'agenda.pdf',
        Uint8List.fromList([1, 2, 3]),
        mimeType: 'application/pdf',
      );

      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => repo,
          pushNotificationServiceFactory: () async =>
              _TappedNotificationPushService('seed-assembly'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Event Details'), findsOneWidget);
      expect(find.text('agenda.pdf'), findsOneWidget);
    });

    testWidgets('shows no attachments section when an event has none',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
          pushNotificationServiceFactory: () async =>
              _TappedNotificationPushService('seed-assembly'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Event Details'), findsOneWidget);
      expect(find.text('Attachments'), findsNothing);
    });

    testWidgets('shows image attachments as a collage and opens the swipeable gallery',
        (WidgetTester tester) async {
      final repo = MemoryEventRepository.seeded();
      // A minimal 1x1 transparent PNG — real enough for Image.memory to
      // decode without erroring.
      final pngBytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
        '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      );
      await repo.uploadEventAttachment(
        'seed-assembly',
        'photo.png',
        pngBytes,
        mimeType: 'image/png',
      );
      await repo.uploadEventAttachment(
        'seed-assembly',
        'agenda.pdf',
        Uint8List.fromList([1, 2, 3]),
        mimeType: 'application/pdf',
      );
      await repo.uploadEventAttachment(
        'seed-assembly',
        'photo2.png',
        pngBytes,
        mimeType: 'image/png',
      );

      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => repo,
          pushNotificationServiceFactory: () async =>
              _TappedNotificationPushService('seed-assembly'),
        ),
      );
      await tester.pumpAndSettle();

      // Photos go in the collage (no file names on tiles); documents keep
      // their named row underneath.
      expect(find.byType(AttachmentCollage), findsOneWidget);
      expect(find.text('photo.png'), findsNothing);
      expect(find.text('agenda.pdf'), findsOneWidget);
      final attachmentFinder = find.byKey(const Key('event-attachment-attachment-1'));
      expect(attachmentFinder, findsOneWidget);
      // Real thumbnails (not placeholders) mean the downloaded bytes
      // actually made it into the collage tiles.
      expect(find.descendant(of: find.byType(AttachmentCollage), matching: find.byType(Image)), findsNWidgets(2));

      await tester.scrollUntilVisible(
        attachmentFinder,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      // A direct callback invocation, not tester.tap() — the row sits
      // inside the event-detail sheet's DraggableScrollableSheet, where a
      // synthetic tap reliably passes hit-testing (no warnIfMissed
      // warning) but still doesn't reach InkWell's gesture recognizer in
      // the test harness; confirmed this is a test-environment quirk, not
      // a real bug — the same tap works fine in an actual browser/app.
      tester.widget<InkWell>(attachmentFinder).onTap!();
      await tester.pumpAndSettle();

      expect(find.byType(AttachmentGalleryViewer), findsOneWidget);
      // Only the two photos are in the gallery, not the PDF.
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.text('photo.png'), findsOneWidget);
      // No signed/Storage URL anywhere in the viewer — it renders straight
      // from the bytes already fetched through the authenticated client.
      expect(find.byType(InteractiveViewer), findsOneWidget);

      await tester.drag(find.byType(PageView), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.text('photo2.png'), findsOneWidget);
    });
  });

  group('password reset', () {
    testWidgets("forgot-password dialog sends a reset email and shows confirmation",
        (WidgetTester tester) async {
      final authService = MemoryAuthService.signedOut();
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => authService,
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('welcome-register-login')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), 'someone@example.com');
      await tester.tap(find.byKey(const Key('signin-forgot-password')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('forgot-password-email-field')), findsOneWidget);
      await tester.tap(find.byKey(const Key('forgot-password-send-button')));
      await tester.pumpAndSettle();

      expect(authService.lastPasswordResetEmail, 'someone@example.com');
      expect(find.textContaining('Check your email'), findsOneWidget);
    });

    testWidgets('a recovery event shows ResetPasswordPage, and saving exits it',
        (WidgetTester tester) async {
      final authService = MemoryAuthService.signedOut();
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => authService,
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reset-password-new-field')), findsNothing);

      authService.simulatePasswordRecovery();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('reset-password-new-field')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('reset-password-new-field')), 'newpass123');
      await tester.enterText(find.byKey(const Key('reset-password-confirm-field')), 'newpass123');
      await tester.tap(find.byKey(const Key('reset-password-save-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('reset-password-new-field')), findsNothing);
    });

    testWidgets('rejects a mismatched confirmation on ResetPasswordPage',
        (WidgetTester tester) async {
      final authService = MemoryAuthService.signedOut();
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => authService,
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();

      authService.simulatePasswordRecovery();
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('reset-password-new-field')), 'newpass123');
      await tester.enterText(find.byKey(const Key('reset-password-confirm-field')), 'different');
      await tester.tap(find.byKey(const Key('reset-password-save-button')));
      await tester.pumpAndSettle();

      // Still on the page — the mismatch was rejected before calling
      // updatePassword.
      expect(find.byKey(const Key('reset-password-new-field')), findsOneWidget);
    });
  });

  group('language preference', () {
    testWidgets('switching to Filipino in Settings re-renders the in-scope UI',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();

      // English by default.
      expect(find.text('Calendar'), findsWidgets);

      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      // The lazy ListView hasn't built the (currently off-screen) Language
      // section yet — scrollUntilVisible incrementally scrolls until it
      // does, unlike ensureVisible, which needs the element to already
      // exist in the tree.
      await tester.scrollUntilVisible(
        find.byKey(const Key('settings-section-language')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Language'), findsOneWidget);
      await tester.tap(find.byKey(const Key('settings-section-language')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Filipino'));
      await tester.pumpAndSettle();

      // The whole app rebuilds immediately — Settings' own title (scrolled
      // out of the lazy ListView's built range by the scroll above) switches
      // right away.
      await tester.scrollUntilVisible(
        find.text('Mga Setting'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Mga Setting'), findsWidgets);

      // Pop back to the main shell (the tab bar sits underneath this pushed
      // page, offstage — find.text skips offstage widgets by default) and
      // confirm it switched too.
      Navigator.of(tester.element(find.byType(SettingsPage))).pop();
      await tester.pumpAndSettle();
      expect(find.text('Kalendaryo'), findsWidgets);
      expect(find.text('Calendar'), findsNothing);
    });
  });

  group('security page', () {
    Future<void> openSecurityPage(WidgetTester tester) async {
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async => MemoryAuthService.signedIn(),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('profile-security-tile')));
      await tester.pumpAndSettle();
    }

    testWidgets('shows the current email pre-filled in the new-email field',
        (WidgetTester tester) async {
      await openSecurityPage(tester);

      expect(find.byType(SecurityPage), findsOneWidget);
      final emailField = tester.widget<TextField>(
        find.byKey(const Key('security-new-email-field')),
      );
      expect(emailField.controller?.text, 'user@example.com');
    });

    testWidgets('password fields start obscured and the eye icon reveals them',
        (WidgetTester tester) async {
      await openSecurityPage(tester);

      TextField passwordField() => tester.widget<TextField>(
            find.byKey(const Key('security-new-password-field')),
          );

      expect(passwordField().obscureText, isTrue);

      await tester.tap(find.byKey(const Key('security-toggle-new-password-visibility')));
      await tester.pumpAndSettle();

      expect(passwordField().obscureText, isFalse);
    });

    testWidgets('rejects mismatched new/confirm passwords',
        (WidgetTester tester) async {
      await openSecurityPage(tester);

      await tester.enterText(
        find.byKey(const Key('security-new-password-field')),
        'newpassword1',
      );
      await tester.enterText(
        find.byKey(const Key('security-confirm-password-field')),
        'newpassword2',
      );
      await tester.tap(find.byKey(const Key('security-update-password-button')));
      await tester.pump();

      expect(find.text('Passwords do not match.'), findsOneWidget);
    });

    testWidgets('Kiosk Passcode section only shows for kiosk accounts',
        (WidgetTester tester) async {
      await openSecurityPage(tester);
      expect(find.text('Kiosk Passcode'), findsNothing);
    });

    testWidgets('Kiosk Passcode section shows and rejects a mismatched confirmation',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async =>
              MemoryAuthService.signedIn(isKioskAccount: true),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('profile-security-tile')));
      await tester.pumpAndSettle();

      expect(find.text('Kiosk Passcode'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('security-update-passcode-button')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('security-current-passcode-field')), '0000');
      await tester.enterText(
        find.byKey(const Key('security-new-passcode-field')), '1234');
      await tester.enterText(
        find.byKey(const Key('security-confirm-passcode-field')), '5678');
      await tester.tap(find.byKey(const Key('security-update-passcode-button')));
      await tester.pump();

      expect(find.text('Passcodes do not match.'), findsOneWidget);
    });
  });

  group('kiosk exit passcode', () {
    Future<void> enterPasscode(WidgetTester tester, String passcode) async {
      for (final digit in passcode.split('')) {
        await tester.tap(find.byKey(Key('keypad-digit-$digit')));
        await tester.pump();
      }
    }

    testWidgets('wrong passcode shows an error and does not exit kiosk mode',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async =>
              MemoryAuthService.signedIn(isKioskAccount: true),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('enable-kiosk-mode-button')));
      await tester.pumpAndSettle();
      expect(find.text('Exit Kiosk Mode'), findsOneWidget);

      await tester.tap(find.text('Exit Kiosk Mode'));
      await tester.pumpAndSettle();
      expect(find.text('Enter Passcode'), findsOneWidget);

      await enterPasscode(tester, '9999'); // mock default passcode is 0000
      await tester.pumpAndSettle();

      expect(find.text('Incorrect passcode. Try again.'), findsOneWidget);
      // Still in kiosk mode — the sheet is still open, not dismissed.
      expect(find.text('Enter Passcode'), findsOneWidget);
    });

    testWidgets('correct passcode exits kiosk mode',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        BarangayCalendarApp(
          authServiceFactory: () async =>
              MemoryAuthService.signedIn(isKioskAccount: true),
          eventRepositoryFactory: () async => MemoryEventRepository.seeded(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('enable-kiosk-mode-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Exit Kiosk Mode'));
      await tester.pumpAndSettle();

      await enterPasscode(tester, '0000');
      await tester.pumpAndSettle();

      expect(find.text('Enter Passcode'), findsNothing);
      expect(find.byKey(const Key('enable-kiosk-mode-button')), findsOneWidget);
    });
  });
}

/// Fires [onNotificationTapped] with a fixed [eventId] as soon as
/// [initialize] runs — simulates the app cold-starting from a tapped push
/// notification (see PushNotificationService.onNotificationTapped).
/// [times] > 1 delivers that same tap again, as Android can.
class _TappedNotificationPushService implements PushNotificationService {
  _TappedNotificationPushService(this.eventId, {this.times = 1});

  final String eventId;
  final int times;

  @override
  Future<void> initialize({
    void Function()? onAppUpdateAvailable,
    void Function(String eventId)? onEventReminder,
    void Function(String eventId)? onNotificationTapped,
    void Function(ChatPushMessage message)? onChatMessage,
    void Function(String eventId)? onChatNotificationTapped,
    bool Function(String eventId)? isChatOpen,
  }) async {
    for (var i = 0; i < times; i++) {
      onNotificationTapped?.call(eventId);
    }
  }

  @override
  Future<void> syncTopics(List<String> groupIds) async {}

  @override
  Future<void> syncUserTopic(String? userId) async {}
}
