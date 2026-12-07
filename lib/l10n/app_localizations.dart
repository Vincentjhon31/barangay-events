import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_fil.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
      : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('fil')
  ];

  /// No description provided for @appTagline.
  ///
  /// In en, this message translates to:
  /// **'Community events, at a glance.'**
  String get appTagline;

  /// No description provided for @loginTitle.
  ///
  /// In en, this message translates to:
  /// **'Login'**
  String get loginTitle;

  /// No description provided for @signUpTitle.
  ///
  /// In en, this message translates to:
  /// **'Create an account'**
  String get signUpTitle;

  /// No description provided for @authSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Use your account to access and publish barangay events.'**
  String get authSubtitle;

  /// No description provided for @nameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get nameLabel;

  /// No description provided for @emailLabel.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get emailLabel;

  /// No description provided for @passwordLabel.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get passwordLabel;

  /// No description provided for @confirmPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Confirm password'**
  String get confirmPasswordLabel;

  /// No description provided for @pleaseWait.
  ///
  /// In en, this message translates to:
  /// **'Please wait...'**
  String get pleaseWait;

  /// No description provided for @createAccountButton.
  ///
  /// In en, this message translates to:
  /// **'Create account'**
  String get createAccountButton;

  /// No description provided for @loginButton.
  ///
  /// In en, this message translates to:
  /// **'Login'**
  String get loginButton;

  /// No description provided for @haveAccountPrompt.
  ///
  /// In en, this message translates to:
  /// **'Already have an account? Login'**
  String get haveAccountPrompt;

  /// No description provided for @needAccountPrompt.
  ///
  /// In en, this message translates to:
  /// **'Need an account? Create one'**
  String get needAccountPrompt;

  /// No description provided for @continueAsGuestButton.
  ///
  /// In en, this message translates to:
  /// **'Continue as Guest'**
  String get continueAsGuestButton;

  /// No description provided for @registerOrLoginButton.
  ///
  /// In en, this message translates to:
  /// **'or Register / Login'**
  String get registerOrLoginButton;

  /// No description provided for @guestRegisterLoginButton.
  ///
  /// In en, this message translates to:
  /// **'Register / Login'**
  String get guestRegisterLoginButton;

  /// No description provided for @authEmailPasswordRequired.
  ///
  /// In en, this message translates to:
  /// **'Email and password are required.'**
  String get authEmailPasswordRequired;

  /// No description provided for @authNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Name is required.'**
  String get authNameRequired;

  /// No description provided for @authPasswordTooShort.
  ///
  /// In en, this message translates to:
  /// **'Password must be at least 6 characters.'**
  String get authPasswordTooShort;

  /// No description provided for @authPasswordsDontMatch.
  ///
  /// In en, this message translates to:
  /// **'Passwords do not match.'**
  String get authPasswordsDontMatch;

  /// No description provided for @authAccountCreated.
  ///
  /// In en, this message translates to:
  /// **'Account created. You may need to confirm your email before signing in.'**
  String get authAccountCreated;

  /// No description provided for @authFailedGeneric.
  ///
  /// In en, this message translates to:
  /// **'Authentication failed.'**
  String get authFailedGeneric;

  /// No description provided for @forgotPasswordLink.
  ///
  /// In en, this message translates to:
  /// **'Forgot password?'**
  String get forgotPasswordLink;

  /// No description provided for @forgotPasswordTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset your password'**
  String get forgotPasswordTitle;

  /// No description provided for @forgotPasswordSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Enter your account\'s email and we\'ll send you a link to set a new password.'**
  String get forgotPasswordSubtitle;

  /// No description provided for @forgotPasswordSendButton.
  ///
  /// In en, this message translates to:
  /// **'Send reset link'**
  String get forgotPasswordSendButton;

  /// No description provided for @forgotPasswordSent.
  ///
  /// In en, this message translates to:
  /// **'Check your email for the reset link. Didn\'t get it? You can send it again.'**
  String get forgotPasswordSent;

  /// No description provided for @resetPasswordTitle.
  ///
  /// In en, this message translates to:
  /// **'Set a new password'**
  String get resetPasswordTitle;

  /// No description provided for @resetPasswordSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a new password for your account.'**
  String get resetPasswordSubtitle;

  /// No description provided for @resetPasswordNewLabel.
  ///
  /// In en, this message translates to:
  /// **'New password'**
  String get resetPasswordNewLabel;

  /// No description provided for @resetPasswordConfirmLabel.
  ///
  /// In en, this message translates to:
  /// **'Confirm new password'**
  String get resetPasswordConfirmLabel;

  /// No description provided for @resetPasswordSaveButton.
  ///
  /// In en, this message translates to:
  /// **'Save new password'**
  String get resetPasswordSaveButton;

  /// No description provided for @resetPasswordSuccess.
  ///
  /// In en, this message translates to:
  /// **'Password updated. You\'re signed in.'**
  String get resetPasswordSuccess;

  /// No description provided for @resetPasswordMismatch.
  ///
  /// In en, this message translates to:
  /// **'Passwords do not match.'**
  String get resetPasswordMismatch;

  /// No description provided for @tabCalendar.
  ///
  /// In en, this message translates to:
  /// **'Calendar'**
  String get tabCalendar;

  /// No description provided for @tabFeed.
  ///
  /// In en, this message translates to:
  /// **'Feed'**
  String get tabFeed;

  /// No description provided for @tabGroups.
  ///
  /// In en, this message translates to:
  /// **'Groups'**
  String get tabGroups;

  /// No description provided for @tabProfile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get tabProfile;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @edit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get edit;

  /// No description provided for @addButton.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get addButton;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Personalize how the app looks.'**
  String get settingsSubtitle;

  /// No description provided for @settingsAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearance;

  /// No description provided for @settingsSystemDefault.
  ///
  /// In en, this message translates to:
  /// **'System default'**
  String get settingsSystemDefault;

  /// No description provided for @settingsLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsLight;

  /// No description provided for @settingsDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsDark;

  /// No description provided for @settingsAppStyle.
  ///
  /// In en, this message translates to:
  /// **'App style'**
  String get settingsAppStyle;

  /// No description provided for @settingsLiquidGlass.
  ///
  /// In en, this message translates to:
  /// **'Liquid Glass'**
  String get settingsLiquidGlass;

  /// No description provided for @settingsLiquidGlassSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Translucent panels and glowing colors'**
  String get settingsLiquidGlassSubtitle;

  /// No description provided for @settingsSolid.
  ///
  /// In en, this message translates to:
  /// **'Solid'**
  String get settingsSolid;

  /// No description provided for @settingsSolidSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Plain colors — faster on most phones'**
  String get settingsSolidSubtitle;

  /// No description provided for @settingsDisplaySize.
  ///
  /// In en, this message translates to:
  /// **'Display size'**
  String get settingsDisplaySize;

  /// No description provided for @settingsDisplaySizeHint.
  ///
  /// In en, this message translates to:
  /// **'Auto fits the screen automatically — pick a fixed size instead if this device (e.g. a kiosk display) needs it locked.'**
  String get settingsDisplaySizeHint;

  /// No description provided for @settingsDisplayAuto.
  ///
  /// In en, this message translates to:
  /// **'Fits the screen automatically'**
  String get settingsDisplayAuto;

  /// No description provided for @settingsDisplayMobile.
  ///
  /// In en, this message translates to:
  /// **'Compact, no scaling'**
  String get settingsDisplayMobile;

  /// No description provided for @settingsDisplayTablet.
  ///
  /// In en, this message translates to:
  /// **'Medium — about 1.5x'**
  String get settingsDisplayTablet;

  /// No description provided for @settingsDisplayWindows.
  ///
  /// In en, this message translates to:
  /// **'Large — about 2x, for kiosk displays'**
  String get settingsDisplayWindows;

  /// No description provided for @settingsLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguage;

  /// No description provided for @settingsLanguageHint.
  ///
  /// In en, this message translates to:
  /// **'Switch the app\'s language. Takes effect immediately.'**
  String get settingsLanguageHint;

  /// No description provided for @settingsLanguageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get settingsLanguageEnglish;

  /// No description provided for @settingsLanguageFilipino.
  ///
  /// In en, this message translates to:
  /// **'Filipino'**
  String get settingsLanguageFilipino;

  /// No description provided for @settingsNotifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get settingsNotifications;

  /// No description provided for @settingsNotificationsHint.
  ///
  /// In en, this message translates to:
  /// **'Get a reminder before an event you can see is about to start.'**
  String get settingsNotificationsHint;

  /// No description provided for @settingsReminderOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get settingsReminderOff;

  /// No description provided for @settingsReminderOneHour.
  ///
  /// In en, this message translates to:
  /// **'1 hour before'**
  String get settingsReminderOneHour;

  /// No description provided for @settingsReminderOneDay.
  ///
  /// In en, this message translates to:
  /// **'1 day before'**
  String get settingsReminderOneDay;

  /// No description provided for @settingsCalendarView.
  ///
  /// In en, this message translates to:
  /// **'Calendar'**
  String get settingsCalendarView;

  /// No description provided for @settingsCalendarViewHint.
  ///
  /// In en, this message translates to:
  /// **'How the Month and Week views show each day\'s events.'**
  String get settingsCalendarViewHint;

  /// No description provided for @settingsCalendarDots.
  ///
  /// In en, this message translates to:
  /// **'Dots'**
  String get settingsCalendarDots;

  /// No description provided for @settingsCalendarDotsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'A small colored dot for each event.'**
  String get settingsCalendarDotsSubtitle;

  /// No description provided for @settingsCalendarTitles.
  ///
  /// In en, this message translates to:
  /// **'Event titles'**
  String get settingsCalendarTitles;

  /// No description provided for @settingsCalendarTitlesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Each event\'s name inside the calendar, like Google Calendar.'**
  String get settingsCalendarTitlesSubtitle;

  /// No description provided for @settingsSeasonal.
  ///
  /// In en, this message translates to:
  /// **'Seasonal theme'**
  String get settingsSeasonal;

  /// No description provided for @settingsSeasonalHint.
  ///
  /// In en, this message translates to:
  /// **'Colors and a small decoration for Christmas, summer and other seasons. The municipality sets the dates.'**
  String get settingsSeasonalHint;

  /// No description provided for @settingsSeasonalOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get settingsSeasonalOn;

  /// No description provided for @settingsSeasonalOnSubtitle.
  ///
  /// In en, this message translates to:
  /// **'With light snow, rain or confetti.'**
  String get settingsSeasonalOnSubtitle;

  /// No description provided for @settingsSeasonalNoEffects.
  ///
  /// In en, this message translates to:
  /// **'On, nothing falling'**
  String get settingsSeasonalNoEffects;

  /// No description provided for @settingsSeasonalNoEffectsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Colors and decoration only.'**
  String get settingsSeasonalNoEffectsSubtitle;

  /// No description provided for @settingsSeasonalOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get settingsSeasonalOff;

  /// No description provided for @settingsSeasonalOffSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Always use the regular look.'**
  String get settingsSeasonalOffSubtitle;

  /// No description provided for @seasonGreeting.
  ///
  /// In en, this message translates to:
  /// **'{season, select, xmas{Merry Christmas!} hearts{Happy Valentine\'s Day!} summer{Enjoy the summer!} rainy{Stay dry this rainy season!} fiesta{Happy Fiesta, Bongabong!} newyear{Happy New Year!} holyweek{A blessed Holy Week} independence{Happy Independence Day!} wika{Celebrating Buwan ng Wika} undas{Remembering our loved ones} other{eBongabong Calendar}}'**
  String seasonGreeting(String season);

  /// No description provided for @seasonHeroSubtitle.
  ///
  /// In en, this message translates to:
  /// **'See what\'s happening in Bongabong'**
  String get seasonHeroSubtitle;

  /// No description provided for @eventReminderNoticeLabel.
  ///
  /// In en, this message translates to:
  /// **'Event reminder'**
  String get eventReminderNoticeLabel;

  /// No description provided for @eventReminderGenericTitle.
  ///
  /// In en, this message translates to:
  /// **'An event you\'re following is coming up soon'**
  String get eventReminderGenericTitle;

  /// No description provided for @calendarViewMonth.
  ///
  /// In en, this message translates to:
  /// **'Month'**
  String get calendarViewMonth;

  /// No description provided for @calendarViewWeek.
  ///
  /// In en, this message translates to:
  /// **'Week'**
  String get calendarViewWeek;

  /// No description provided for @calendarViewList.
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get calendarViewList;

  /// No description provided for @calendarViewFull.
  ///
  /// In en, this message translates to:
  /// **'Day'**
  String get calendarViewFull;

  /// No description provided for @addEventButton.
  ///
  /// In en, this message translates to:
  /// **'Add event'**
  String get addEventButton;

  /// No description provided for @upcomingHeader.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get upcomingHeader;

  /// No description provided for @eventsForDate.
  ///
  /// In en, this message translates to:
  /// **'Events for {date}'**
  String eventsForDate(String date);

  /// No description provided for @noEventsForDate.
  ///
  /// In en, this message translates to:
  /// **'No events for {date}'**
  String noEventsForDate(String date);

  /// No description provided for @nothingTodayFallback.
  ///
  /// In en, this message translates to:
  /// **'Nothing today — here\'s what\'s coming up:'**
  String get nothingTodayFallback;

  /// No description provided for @calendarSearchLabel.
  ///
  /// In en, this message translates to:
  /// **'Search events'**
  String get calendarSearchLabel;

  /// No description provided for @calendarSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Title, location, or who posted it'**
  String get calendarSearchHint;

  /// No description provided for @deleteEventTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete event'**
  String get deleteEventTitle;

  /// No description provided for @deleteEventConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete \"{title}\"? This cannot be undone.'**
  String deleteEventConfirm(String title);

  /// No description provided for @feedTitle.
  ///
  /// In en, this message translates to:
  /// **'Feed'**
  String get feedTitle;

  /// No description provided for @feedSubtitle.
  ///
  /// In en, this message translates to:
  /// **'New events from people you follow and the community.'**
  String get feedSubtitle;

  /// No description provided for @feedSearchLabel.
  ///
  /// In en, this message translates to:
  /// **'Search the feed'**
  String get feedSearchLabel;

  /// No description provided for @feedSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Title, location, or who posted it'**
  String get feedSearchHint;

  /// No description provided for @feedSortTooltip.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get feedSortTooltip;

  /// No description provided for @feedSortNewest.
  ///
  /// In en, this message translates to:
  /// **'Newest posted'**
  String get feedSortNewest;

  /// No description provided for @feedSortOldest.
  ///
  /// In en, this message translates to:
  /// **'Oldest posted'**
  String get feedSortOldest;

  /// No description provided for @feedSortUpcoming.
  ///
  /// In en, this message translates to:
  /// **'Event date (upcoming first)'**
  String get feedSortUpcoming;

  /// No description provided for @feedSortTitle.
  ///
  /// In en, this message translates to:
  /// **'Title (A–Z)'**
  String get feedSortTitle;

  /// No description provided for @feedTomorrow.
  ///
  /// In en, this message translates to:
  /// **'Tomorrow'**
  String get feedTomorrow;

  /// No description provided for @clearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get clearSearch;

  /// No description provided for @feedEmptyFiltered.
  ///
  /// In en, this message translates to:
  /// **'No posts match your search or filter.'**
  String get feedEmptyFiltered;

  /// No description provided for @feedEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet. Join groups from the Groups tab to see their events, or check back for public announcements.'**
  String get feedEmpty;

  /// No description provided for @previousPage.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get previousPage;

  /// No description provided for @nextPage.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get nextPage;

  /// No description provided for @pageOfTotal.
  ///
  /// In en, this message translates to:
  /// **'Page {current} of {total}'**
  String pageOfTotal(int current, int total);

  /// No description provided for @groupsTitle.
  ///
  /// In en, this message translates to:
  /// **'Groups'**
  String get groupsTitle;

  /// No description provided for @groupsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Like group chats, but for events everyone should see.'**
  String get groupsSubtitle;

  /// No description provided for @searchGroups.
  ///
  /// In en, this message translates to:
  /// **'Search groups'**
  String get searchGroups;

  /// No description provided for @closeSearch.
  ///
  /// In en, this message translates to:
  /// **'Close search'**
  String get closeSearch;

  /// No description provided for @groupsCreateTile.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get groupsCreateTile;

  /// No description provided for @groupsCreateCaption.
  ///
  /// In en, this message translates to:
  /// **'Start a new group'**
  String get groupsCreateCaption;

  /// No description provided for @groupsCreateLguOnly.
  ///
  /// In en, this message translates to:
  /// **'LGU members only'**
  String get groupsCreateLguOnly;

  /// No description provided for @groupsJoinTile.
  ///
  /// In en, this message translates to:
  /// **'Join a code'**
  String get groupsJoinTile;

  /// No description provided for @groupsJoinCaption.
  ///
  /// In en, this message translates to:
  /// **'Type or scan an invite code'**
  String get groupsJoinCaption;

  /// No description provided for @myGroupsHeader.
  ///
  /// In en, this message translates to:
  /// **'My Groups ({count})'**
  String myGroupsHeader(int count);

  /// No description provided for @myGroupsEmpty.
  ///
  /// In en, this message translates to:
  /// **'You are not in any group yet. Use \"Add a group\" below to create one, search, or enter a code.'**
  String get myGroupsEmpty;

  /// No description provided for @joinRequestsHeader.
  ///
  /// In en, this message translates to:
  /// **'Join requests ({count})'**
  String joinRequestsHeader(int count);

  /// No description provided for @accountSectionHeader.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get accountSectionHeader;

  /// No description provided for @profileInformationTile.
  ///
  /// In en, this message translates to:
  /// **'Profile Information'**
  String get profileInformationTile;

  /// No description provided for @profileInformationCaption.
  ///
  /// In en, this message translates to:
  /// **'Name, department, contact and address'**
  String get profileInformationCaption;

  /// No description provided for @settingsTile.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTile;

  /// No description provided for @settingsTileCaption.
  ///
  /// In en, this message translates to:
  /// **'Appearance and app preferences'**
  String get settingsTileCaption;

  /// No description provided for @aboutTile.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get aboutTile;

  /// No description provided for @aboutTileCaption.
  ///
  /// In en, this message translates to:
  /// **'Version, updates, and what\'s new'**
  String get aboutTileCaption;

  /// No description provided for @signOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signOut;

  /// No description provided for @defaultMemberName.
  ///
  /// In en, this message translates to:
  /// **'Barangay Member'**
  String get defaultMemberName;

  /// No description provided for @noEmailAvailable.
  ///
  /// In en, this message translates to:
  /// **'No email available'**
  String get noEmailAvailable;

  /// No description provided for @searchByName.
  ///
  /// In en, this message translates to:
  /// **'Search by name'**
  String get searchByName;

  /// No description provided for @searchHintExample.
  ///
  /// In en, this message translates to:
  /// **'e.g. Mayor'**
  String get searchHintExample;

  /// No description provided for @searchButton.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get searchButton;

  /// No description provided for @noGroupsFound.
  ///
  /// In en, this message translates to:
  /// **'No groups found. Try another name, or ask for the code.'**
  String get noGroupsFound;

  /// No description provided for @privateGroupsHint.
  ///
  /// In en, this message translates to:
  /// **'Private groups won\'t show up here — you\'ll need their code.'**
  String get privateGroupsHint;

  /// No description provided for @declineButton.
  ///
  /// In en, this message translates to:
  /// **'Decline'**
  String get declineButton;

  /// No description provided for @acceptButton.
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get acceptButton;

  /// No description provided for @wantsToJoinGroup.
  ///
  /// In en, this message translates to:
  /// **'wants to join \"{groupName}\"'**
  String wantsToJoinGroup(String groupName);

  /// No description provided for @copyGroupCode.
  ///
  /// In en, this message translates to:
  /// **'Copy group code'**
  String get copyGroupCode;

  /// No description provided for @leaveButton.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get leaveButton;

  /// No description provided for @memberCountWithCode.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} member} other{{count} members}} • code {code}'**
  String memberCountWithCode(int count, String code);

  /// No description provided for @memberCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} member} other{{count} members}}'**
  String memberCount(int count);

  /// No description provided for @joinedButton.
  ///
  /// In en, this message translates to:
  /// **'Joined'**
  String get joinedButton;

  /// No description provided for @joinButton.
  ///
  /// In en, this message translates to:
  /// **'Join'**
  String get joinButton;

  /// No description provided for @eventTypeAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get eventTypeAll;

  /// No description provided for @eventTypePublic.
  ///
  /// In en, this message translates to:
  /// **'Public'**
  String get eventTypePublic;

  /// No description provided for @eventTypeGroup.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get eventTypeGroup;

  /// No description provided for @eventTypePersonal.
  ///
  /// In en, this message translates to:
  /// **'Personal'**
  String get eventTypePersonal;

  /// No description provided for @eventColorLabel.
  ///
  /// In en, this message translates to:
  /// **'Color label'**
  String get eventColorLabel;

  /// No description provided for @randomColorTooltip.
  ///
  /// In en, this message translates to:
  /// **'Pick a random color'**
  String get randomColorTooltip;

  /// No description provided for @randomColorHint.
  ///
  /// In en, this message translates to:
  /// **'No color picked? A random one will be assigned when you save.'**
  String get randomColorHint;

  /// No description provided for @postedToGroupLabel.
  ///
  /// In en, this message translates to:
  /// **'Posted to {group}'**
  String postedToGroupLabel(String group);

  /// No description provided for @groupFilterPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Filter groups'**
  String get groupFilterPickerTitle;

  /// No description provided for @groupFilterPickerSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose which of your groups\' events show up as Group events.'**
  String get groupFilterPickerSubtitle;

  /// No description provided for @groupFilterPickerApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get groupFilterPickerApply;

  /// No description provided for @eventDetailsTitle.
  ///
  /// In en, this message translates to:
  /// **'Event Details'**
  String get eventDetailsTitle;

  /// No description provided for @shareEvent.
  ///
  /// In en, this message translates to:
  /// **'Share event'**
  String get shareEvent;

  /// No description provided for @detailTime.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get detailTime;

  /// No description provided for @detailLocation.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get detailLocation;

  /// No description provided for @detailPostedBy.
  ///
  /// In en, this message translates to:
  /// **'Posted by'**
  String get detailPostedBy;

  /// No description provided for @postedByPrefix.
  ///
  /// In en, this message translates to:
  /// **'By {name}'**
  String postedByPrefix(String name);

  /// No description provided for @detailDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get detailDescription;

  /// No description provided for @detailAttachment.
  ///
  /// In en, this message translates to:
  /// **'Attachment'**
  String get detailAttachment;

  /// No description provided for @attachmentAvailable.
  ///
  /// In en, this message translates to:
  /// **'Attachment available'**
  String get attachmentAvailable;

  /// No description provided for @comingSoon.
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get comingSoon;

  /// No description provided for @editEventMenuItem.
  ///
  /// In en, this message translates to:
  /// **'Edit event'**
  String get editEventMenuItem;

  /// No description provided for @deleteEventMenuItem.
  ///
  /// In en, this message translates to:
  /// **'Delete event'**
  String get deleteEventMenuItem;

  /// No description provided for @groupEventFallbackName.
  ///
  /// In en, this message translates to:
  /// **'Group event'**
  String get groupEventFallbackName;

  /// No description provided for @loadingMembers.
  ///
  /// In en, this message translates to:
  /// **'Loading members…'**
  String get loadingMembers;

  /// No description provided for @fileTypePdf.
  ///
  /// In en, this message translates to:
  /// **'PDF Document'**
  String get fileTypePdf;

  /// No description provided for @fileTypeImage.
  ///
  /// In en, this message translates to:
  /// **'Image'**
  String get fileTypeImage;

  /// No description provided for @fileTypeVideo.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get fileTypeVideo;

  /// No description provided for @fileTypeWord.
  ///
  /// In en, this message translates to:
  /// **'Word Document'**
  String get fileTypeWord;

  /// No description provided for @fileTypeSpreadsheet.
  ///
  /// In en, this message translates to:
  /// **'Spreadsheet'**
  String get fileTypeSpreadsheet;

  /// No description provided for @addedEventToGroup.
  ///
  /// In en, this message translates to:
  /// **'Added \"{title}\" to {groupName}.'**
  String addedEventToGroup(String title, String groupName);

  /// No description provided for @addedEventToCalendar.
  ///
  /// In en, this message translates to:
  /// **'Added \"{title}\" to the calendar.'**
  String addedEventToCalendar(String title);

  /// No description provided for @editEventTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Event'**
  String get editEventTitle;

  /// No description provided for @addEventTitle.
  ///
  /// In en, this message translates to:
  /// **'Add Event'**
  String get addEventTitle;

  /// No description provided for @editEventSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Update the details for this event.'**
  String get editEventSubtitle;

  /// No description provided for @addEventSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Share something happening in the barangay.'**
  String get addEventSubtitle;

  /// No description provided for @typeHelperGroup.
  ///
  /// In en, this message translates to:
  /// **'Only members of the group you pick can see this.'**
  String get typeHelperGroup;

  /// No description provided for @typeHelperPersonal.
  ///
  /// In en, this message translates to:
  /// **'Only you can see this.'**
  String get typeHelperPersonal;

  /// No description provided for @typeHelperPublic.
  ///
  /// In en, this message translates to:
  /// **'Everyone in the app can see this.'**
  String get typeHelperPublic;

  /// No description provided for @typeHelperRestrictedSuffix.
  ///
  /// In en, this message translates to:
  /// **'Only verified LGU members can post Group events, and only the admin can post Public events.'**
  String get typeHelperRestrictedSuffix;

  /// No description provided for @personalEventLabel.
  ///
  /// In en, this message translates to:
  /// **'Personal event'**
  String get personalEventLabel;

  /// No description provided for @noGroupsYetError.
  ///
  /// In en, this message translates to:
  /// **'You have no groups yet — create one in the Groups tab first.'**
  String get noGroupsYetError;

  /// No description provided for @postToGroupLabel.
  ///
  /// In en, this message translates to:
  /// **'Post to group'**
  String get postToGroupLabel;

  /// No description provided for @eventTitleLabel.
  ///
  /// In en, this message translates to:
  /// **'Event title'**
  String get eventTitleLabel;

  /// No description provided for @eventTitleHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Barangay Assembly'**
  String get eventTitleHint;

  /// No description provided for @locationHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Barangay Hall — optional'**
  String get locationHint;

  /// No description provided for @locationOtherOption.
  ///
  /// In en, this message translates to:
  /// **'Other (type manually)'**
  String get locationOtherOption;

  /// No description provided for @locationCustomLabel.
  ///
  /// In en, this message translates to:
  /// **'Custom location'**
  String get locationCustomLabel;

  /// No description provided for @contactNumberLabel.
  ///
  /// In en, this message translates to:
  /// **'Contact number (optional)'**
  String get contactNumberLabel;

  /// No description provided for @contactNumberHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. 0912 345 6789'**
  String get contactNumberHint;

  /// No description provided for @detailContact.
  ///
  /// In en, this message translates to:
  /// **'Contact'**
  String get detailContact;

  /// No description provided for @callButtonTooltip.
  ///
  /// In en, this message translates to:
  /// **'Call'**
  String get callButtonTooltip;

  /// No description provided for @manilaClockTooltip.
  ///
  /// In en, this message translates to:
  /// **'Philippine Standard Time (Asia/Manila)'**
  String get manilaClockTooltip;

  /// No description provided for @manilaClockSemantics.
  ///
  /// In en, this message translates to:
  /// **'Philippine time {time}, {date}'**
  String manilaClockSemantics(String time, String date);

  /// No description provided for @eventChatButtonTooltip.
  ///
  /// In en, this message translates to:
  /// **'Open event chat'**
  String get eventChatButtonTooltip;

  /// No description provided for @eventChatTitle.
  ///
  /// In en, this message translates to:
  /// **'Event chat'**
  String get eventChatTitle;

  /// No description provided for @eventChatSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Everyone who can see this event can read and join in.'**
  String get eventChatSubtitle;

  /// No description provided for @eventChatEmpty.
  ///
  /// In en, this message translates to:
  /// **'No messages yet. Say hello! 👋'**
  String get eventChatEmpty;

  /// No description provided for @eventChatInputHint.
  ///
  /// In en, this message translates to:
  /// **'Write a message…'**
  String get eventChatInputHint;

  /// No description provided for @eventChatSendTooltip.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get eventChatSendTooltip;

  /// No description provided for @eventChatLikeTooltip.
  ///
  /// In en, this message translates to:
  /// **'Send a thumbs up'**
  String get eventChatLikeTooltip;

  /// No description provided for @eventChatEmojiTooltip.
  ///
  /// In en, this message translates to:
  /// **'Emoji'**
  String get eventChatEmojiTooltip;

  /// No description provided for @eventChatKeyboardTooltip.
  ///
  /// In en, this message translates to:
  /// **'Keyboard'**
  String get eventChatKeyboardTooltip;

  /// No description provided for @eventChatSendFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send your message. Check your connection and try again.'**
  String get eventChatSendFailed;

  /// No description provided for @eventChatLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the chat. Check your connection and try again.'**
  String get eventChatLoadFailed;

  /// No description provided for @eventChatRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get eventChatRetry;

  /// No description provided for @eventChatCopyMessage.
  ///
  /// In en, this message translates to:
  /// **'Copy text'**
  String get eventChatCopyMessage;

  /// No description provided for @eventChatCopied.
  ///
  /// In en, this message translates to:
  /// **'Message copied.'**
  String get eventChatCopied;

  /// No description provided for @eventChatDeleteMessage.
  ///
  /// In en, this message translates to:
  /// **'Delete message'**
  String get eventChatDeleteMessage;

  /// No description provided for @eventChatMessageDeleted.
  ///
  /// In en, this message translates to:
  /// **'Message deleted.'**
  String get eventChatMessageDeleted;

  /// No description provided for @eventChatDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t delete the message.'**
  String get eventChatDeleteFailed;

  /// No description provided for @eventChatEditMessage.
  ///
  /// In en, this message translates to:
  /// **'Edit message'**
  String get eventChatEditMessage;

  /// No description provided for @eventChatEditing.
  ///
  /// In en, this message translates to:
  /// **'Editing message'**
  String get eventChatEditing;

  /// No description provided for @eventChatCancelEdit.
  ///
  /// In en, this message translates to:
  /// **'Cancel editing'**
  String get eventChatCancelEdit;

  /// No description provided for @eventChatSaveEdit.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get eventChatSaveEdit;

  /// No description provided for @eventChatEdited.
  ///
  /// In en, this message translates to:
  /// **'Edited'**
  String get eventChatEdited;

  /// No description provided for @eventChatEditFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save your changes. Check your connection and try again.'**
  String get eventChatEditFailed;

  /// No description provided for @eventChatYouDeleted.
  ///
  /// In en, this message translates to:
  /// **'You deleted a message'**
  String get eventChatYouDeleted;

  /// No description provided for @eventChatUserDeleted.
  ///
  /// In en, this message translates to:
  /// **'{name} deleted a message'**
  String eventChatUserDeleted(String name);

  /// No description provided for @eventChatRemovedByYou.
  ///
  /// In en, this message translates to:
  /// **'You removed this message'**
  String get eventChatRemovedByYou;

  /// No description provided for @eventChatRemovedByModerator.
  ///
  /// In en, this message translates to:
  /// **'This message was removed by a moderator'**
  String get eventChatRemovedByModerator;

  /// No description provided for @eventChatDeleteConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this message?'**
  String get eventChatDeleteConfirmTitle;

  /// No description provided for @eventChatDeleteConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'It will be removed for everyone. The chat will show that a message was deleted.'**
  String get eventChatDeleteConfirmBody;

  /// No description provided for @eventChatDeleteConfirmButton.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get eventChatDeleteConfirmButton;

  /// No description provided for @eventChatNoticeLabel.
  ///
  /// In en, this message translates to:
  /// **'New message · {event}'**
  String eventChatNoticeLabel(String event);

  /// No description provided for @eventChatNoticeGenericLabel.
  ///
  /// In en, this message translates to:
  /// **'New chat message'**
  String get eventChatNoticeGenericLabel;

  /// No description provided for @eventChatIndicatorTooltip.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 chat message} other{{count} chat messages}}'**
  String eventChatIndicatorTooltip(int count);

  /// No description provided for @eventChatIndicatorUnreadTooltip.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 chat message · new} other{{count} chat messages · new}}'**
  String eventChatIndicatorUnreadTooltip(int count);

  /// No description provided for @chatsButton.
  ///
  /// In en, this message translates to:
  /// **'Chats'**
  String get chatsButton;

  /// No description provided for @chatsButtonTooltip.
  ///
  /// In en, this message translates to:
  /// **'Your chats'**
  String get chatsButtonTooltip;

  /// No description provided for @chatsButtonUnreadTooltip.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Your chats · 1 unread} other{Your chats · {count} unread}}'**
  String chatsButtonUnreadTooltip(int count);

  /// No description provided for @chatsTitle.
  ///
  /// In en, this message translates to:
  /// **'Chats'**
  String get chatsTitle;

  /// No description provided for @chatsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Every event chat you\'re in, newest first.'**
  String get chatsSubtitle;

  /// No description provided for @chatsSearchLabel.
  ///
  /// In en, this message translates to:
  /// **'Search chats'**
  String get chatsSearchLabel;

  /// No description provided for @chatsSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Event name, or words in a message'**
  String get chatsSearchHint;

  /// No description provided for @chatsFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get chatsFilterAll;

  /// No description provided for @chatsFilterUnread.
  ///
  /// In en, this message translates to:
  /// **'Unread'**
  String get chatsFilterUnread;

  /// No description provided for @chatsFilterGroups.
  ///
  /// In en, this message translates to:
  /// **'Groups'**
  String get chatsFilterGroups;

  /// No description provided for @chatsFilterPublic.
  ///
  /// In en, this message translates to:
  /// **'Public'**
  String get chatsFilterPublic;

  /// No description provided for @chatsTypePublic.
  ///
  /// In en, this message translates to:
  /// **'Public'**
  String get chatsTypePublic;

  /// No description provided for @chatsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No chats yet. Open an event and tap its chat button to start one. Chats you join, chats on your own events, and your groups\' chats all show up here.'**
  String get chatsEmpty;

  /// No description provided for @chatsEmptyFiltered.
  ///
  /// In en, this message translates to:
  /// **'No chats match.'**
  String get chatsEmptyFiltered;

  /// No description provided for @chatsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the latest messages. Check your connection and try again.'**
  String get chatsLoadFailed;

  /// No description provided for @chatsPreviewYou.
  ///
  /// In en, this message translates to:
  /// **'You: {message}'**
  String chatsPreviewYou(String message);

  /// No description provided for @chatsPreviewOther.
  ///
  /// In en, this message translates to:
  /// **'{name}: {message}'**
  String chatsPreviewOther(String name, String message);

  /// No description provided for @chatsMessageCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 message} other{{count} messages}}'**
  String chatsMessageCount(int count);

  /// No description provided for @chatsSectionChats.
  ///
  /// In en, this message translates to:
  /// **'Chats'**
  String get chatsSectionChats;

  /// No description provided for @chatsSectionMessages.
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get chatsSectionMessages;

  /// No description provided for @chatsSearchTooShort.
  ///
  /// In en, this message translates to:
  /// **'Type at least 2 letters to search inside messages.'**
  String get chatsSearchTooShort;

  /// No description provided for @chatsSearchNoChats.
  ///
  /// In en, this message translates to:
  /// **'No chat names match.'**
  String get chatsSearchNoChats;

  /// No description provided for @chatsSearchNoMessages.
  ///
  /// In en, this message translates to:
  /// **'No messages contain \"{query}\".'**
  String chatsSearchNoMessages(String query);

  /// No description provided for @chatsSearchFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t search messages. Check your connection and try again.'**
  String get chatsSearchFailed;

  /// No description provided for @moreDatesTitle.
  ///
  /// In en, this message translates to:
  /// **'More dates'**
  String get moreDatesTitle;

  /// No description provided for @moreDatesHint.
  ///
  /// In en, this message translates to:
  /// **'Same time and place on other days, like every weekend. Each date gets its own reminders, and everyone shares one chat and the same files.'**
  String get moreDatesHint;

  /// No description provided for @moreDatesAdd.
  ///
  /// In en, this message translates to:
  /// **'Add a date'**
  String get moreDatesAdd;

  /// No description provided for @moreDatesRepeatWeekly.
  ///
  /// In en, this message translates to:
  /// **'Repeat every week'**
  String get moreDatesRepeatWeekly;

  /// No description provided for @moreDatesPickHelp.
  ///
  /// In en, this message translates to:
  /// **'Pick dates'**
  String get moreDatesPickHelp;

  /// No description provided for @moreDatesPickHint.
  ///
  /// In en, this message translates to:
  /// **'Tap days to add or remove them. Grey days would overlap a date already picked.'**
  String get moreDatesPickHint;

  /// No description provided for @moreDatesDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get moreDatesDone;

  /// No description provided for @moreDatesRepeatUntil.
  ///
  /// In en, this message translates to:
  /// **'Repeat every week until'**
  String get moreDatesRepeatUntil;

  /// No description provided for @moreDatesFirst.
  ///
  /// In en, this message translates to:
  /// **'First date'**
  String get moreDatesFirst;

  /// No description provided for @moreDatesRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove this date'**
  String get moreDatesRemove;

  /// No description provided for @moreDatesCount.
  ///
  /// In en, this message translates to:
  /// **'{count} dates'**
  String moreDatesCount(int count);

  /// No description provided for @moreDatesSomeOverlap.
  ///
  /// In en, this message translates to:
  /// **'Some dates overlap each other. Remove one, or make the event shorter.'**
  String get moreDatesSomeOverlap;

  /// No description provided for @moreDatesTooMany.
  ///
  /// In en, this message translates to:
  /// **'An event can have up to {max} dates.'**
  String moreDatesTooMany(int max);

  /// No description provided for @moreDatesTooLongForWeekly.
  ///
  /// In en, this message translates to:
  /// **'An event longer than 6 days can\'t repeat every week. Add its dates one by one instead.'**
  String get moreDatesTooLongForWeekly;

  /// No description provided for @moreDatesAdded.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No dates added: those weeks overlap dates already on the list.} =1{Added 1 date.} other{Added {count} dates.}}'**
  String moreDatesAdded(int count);

  /// No description provided for @moreDatesSomeFailed.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 date couldn\'t be saved. Check your connection, then edit the event to add it again.} other{{count} dates couldn\'t be saved. Check your connection, then edit the event to add them again.}}'**
  String moreDatesSomeFailed(int count);

  /// No description provided for @moreDatesCreatorOnly.
  ///
  /// In en, this message translates to:
  /// **'Only the person who posted this event can add or remove its dates.'**
  String get moreDatesCreatorOnly;

  /// No description provided for @editingOneDateNote.
  ///
  /// In en, this message translates to:
  /// **'This is one date of an event on several dates. Your changes apply to this date only.'**
  String get editingOneDateNote;

  /// No description provided for @editingAllDatesNote.
  ///
  /// In en, this message translates to:
  /// **'Your changes apply to all {count} dates of this event.'**
  String editingAllDatesNote(int count);

  /// No description provided for @seriesEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit which dates?'**
  String get seriesEditTitle;

  /// No description provided for @seriesDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete which dates?'**
  String get seriesDeleteTitle;

  /// No description provided for @seriesScopeBody.
  ///
  /// In en, this message translates to:
  /// **'\"{title}\" is on {count} dates.'**
  String seriesScopeBody(String title, int count);

  /// No description provided for @seriesThisDate.
  ///
  /// In en, this message translates to:
  /// **'Only this date'**
  String get seriesThisDate;

  /// No description provided for @seriesAllDates.
  ///
  /// In en, this message translates to:
  /// **'All {count} dates'**
  String seriesAllDates(int count);

  /// No description provided for @detailDates.
  ///
  /// In en, this message translates to:
  /// **'Dates'**
  String get detailDates;

  /// No description provided for @feedMoreDates.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{+1 more date} other{+{count} more dates}}'**
  String feedMoreDates(int count);

  /// No description provided for @typeHelperCalendar.
  ///
  /// In en, this message translates to:
  /// **'Everyone sees it under the {calendar} tab, and everyone gets a notification.'**
  String typeHelperCalendar(String calendar);

  /// No description provided for @attachmentsHint.
  ///
  /// In en, this message translates to:
  /// **'Up to 5 files: pictures, PDFs, or Office documents. Pictures are made smaller automatically.'**
  String get attachmentsHint;

  /// No description provided for @attachmentsSomeFailed.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file couldn\'t be uploaded. You can add it again from Edit.} other{{count} files couldn\'t be uploaded. You can add them again from Edit.}}'**
  String attachmentsSomeFailed(int count);

  /// No description provided for @avatarOwnPhotoTitle.
  ///
  /// In en, this message translates to:
  /// **'Your own photo'**
  String get avatarOwnPhotoTitle;

  /// No description provided for @avatarOwnPhotoHint.
  ///
  /// In en, this message translates to:
  /// **'Choose a photo from your gallery. It\'s cropped to a square and shown wherever your profile picture appears.'**
  String get avatarOwnPhotoHint;

  /// No description provided for @avatarUploadPhotoButton.
  ///
  /// In en, this message translates to:
  /// **'Upload a photo'**
  String get avatarUploadPhotoButton;

  /// No description provided for @avatarChangePhotoButton.
  ///
  /// In en, this message translates to:
  /// **'Change photo'**
  String get avatarChangePhotoButton;

  /// No description provided for @avatarUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t upload your photo.'**
  String get avatarUploadFailed;

  /// No description provided for @avatarNotAPicture.
  ///
  /// In en, this message translates to:
  /// **'That file isn\'t a picture the app can use. Try a JPG or PNG photo.'**
  String get avatarNotAPicture;

  /// No description provided for @whatsNewGotIt.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get whatsNewGotIt;

  /// No description provided for @whatsNewSeeButton.
  ///
  /// In en, this message translates to:
  /// **'See what\'s new'**
  String get whatsNewSeeButton;

  /// No description provided for @whatsNewThisVersion.
  ///
  /// In en, this message translates to:
  /// **'What\'s new in this version'**
  String get whatsNewThisVersion;

  /// No description provided for @eventChatYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get eventChatYou;

  /// No description provided for @eventChatSomeone.
  ///
  /// In en, this message translates to:
  /// **'Someone'**
  String get eventChatSomeone;

  /// No description provided for @eventChatToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get eventChatToday;

  /// No description provided for @eventChatYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get eventChatYesterday;

  /// No description provided for @callLinkError.
  ///
  /// In en, this message translates to:
  /// **'Could not open the phone dialer.'**
  String get callLinkError;

  /// No description provided for @addToGoogleCalendar.
  ///
  /// In en, this message translates to:
  /// **'Add to Google Calendar'**
  String get addToGoogleCalendar;

  /// No description provided for @googleCalendarError.
  ///
  /// In en, this message translates to:
  /// **'Could not open Google Calendar.'**
  String get googleCalendarError;

  /// No description provided for @attachmentsSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Attachments'**
  String get attachmentsSectionTitle;

  /// No description provided for @attachmentOpenError.
  ///
  /// In en, this message translates to:
  /// **'Could not open this attachment.'**
  String get attachmentOpenError;

  /// No description provided for @addAttachmentButton.
  ///
  /// In en, this message translates to:
  /// **'Add photos or files'**
  String get addAttachmentButton;

  /// No description provided for @takePhotoButton.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get takePhotoButton;

  /// No description provided for @cameraShutter.
  ///
  /// In en, this message translates to:
  /// **'Take the photo'**
  String get cameraShutter;

  /// No description provided for @cameraSwitch.
  ///
  /// In en, this message translates to:
  /// **'Switch camera'**
  String get cameraSwitch;

  /// No description provided for @cameraRetake.
  ///
  /// In en, this message translates to:
  /// **'Retake'**
  String get cameraRetake;

  /// No description provided for @cameraUsePhoto.
  ///
  /// In en, this message translates to:
  /// **'Use photo'**
  String get cameraUsePhoto;

  /// No description provided for @cameraNotFound.
  ///
  /// In en, this message translates to:
  /// **'No camera found on this device.'**
  String get cameraNotFound;

  /// No description provided for @cameraPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'eBongabong Calendar isn\'t allowed to use the camera. Allow it in your device\'s settings, then try again.'**
  String get cameraPermissionDenied;

  /// No description provided for @cameraError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t use the camera. Please try again.'**
  String get cameraError;

  /// No description provided for @attachmentTooLarge.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" is too large (max 20 MB).'**
  String attachmentTooLarge(String name);

  /// No description provided for @attachmentLimitReached.
  ///
  /// In en, this message translates to:
  /// **'You can attach up to {max} files per event.'**
  String attachmentLimitReached(int max);

  /// No description provided for @attachmentUploadError.
  ///
  /// In en, this message translates to:
  /// **'Could not upload \"{name}\".'**
  String attachmentUploadError(String name);

  /// No description provided for @attachmentPickError.
  ///
  /// In en, this message translates to:
  /// **'Could not open the file picker. Please try again.'**
  String get attachmentPickError;

  /// No description provided for @manageLocationsTile.
  ///
  /// In en, this message translates to:
  /// **'Manage Locations'**
  String get manageLocationsTile;

  /// No description provided for @manageLocationsTileCaption.
  ///
  /// In en, this message translates to:
  /// **'LGU venues offered as quick picks in Add Event'**
  String get manageLocationsTileCaption;

  /// No description provided for @manageLocationsTitle.
  ///
  /// In en, this message translates to:
  /// **'Manage Locations'**
  String get manageLocationsTitle;

  /// No description provided for @manageLocationsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Admins only. Shown as quick picks in Add Event\'s Location field for every account.'**
  String get manageLocationsSubtitle;

  /// No description provided for @manageLocationsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No locations yet. Add one above.'**
  String get manageLocationsEmpty;

  /// No description provided for @locationNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Location name'**
  String get locationNameLabel;

  /// No description provided for @additionalDetailsLabel.
  ///
  /// In en, this message translates to:
  /// **'Additional Details (optional)'**
  String get additionalDetailsLabel;

  /// No description provided for @additionalDetailsHint.
  ///
  /// In en, this message translates to:
  /// **'Add a short note for residents'**
  String get additionalDetailsHint;

  /// No description provided for @multiDayEventLabel.
  ///
  /// In en, this message translates to:
  /// **'Multi-day event'**
  String get multiDayEventLabel;

  /// No description provided for @multiDayEventHint.
  ///
  /// In en, this message translates to:
  /// **'Spans more than one day, e.g. a 3-day fiesta.'**
  String get multiDayEventHint;

  /// No description provided for @startDateLabel.
  ///
  /// In en, this message translates to:
  /// **'Start date'**
  String get startDateLabel;

  /// No description provided for @endDateLabel.
  ///
  /// In en, this message translates to:
  /// **'End date'**
  String get endDateLabel;

  /// No description provided for @dateLabel.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get dateLabel;

  /// No description provided for @defaultStartTimeLabel.
  ///
  /// In en, this message translates to:
  /// **'Default start time'**
  String get defaultStartTimeLabel;

  /// No description provided for @startTimeLabel.
  ///
  /// In en, this message translates to:
  /// **'Start time'**
  String get startTimeLabel;

  /// No description provided for @defaultEndTimeLabel.
  ///
  /// In en, this message translates to:
  /// **'Default end time'**
  String get defaultEndTimeLabel;

  /// No description provided for @endTimeLabel.
  ///
  /// In en, this message translates to:
  /// **'End time'**
  String get endTimeLabel;

  /// No description provided for @changeButton.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get changeButton;

  /// No description provided for @overlapsWithOne.
  ///
  /// In en, this message translates to:
  /// **'Overlaps with an event at the same location:'**
  String get overlapsWithOne;

  /// No description provided for @overlapsWithMany.
  ///
  /// In en, this message translates to:
  /// **'Overlaps with {count} events at the same location:'**
  String overlapsWithMany(int count);

  /// No description provided for @adjustOverlapHint.
  ///
  /// In en, this message translates to:
  /// **'Change the time, date, or location to clear the overlap.'**
  String get adjustOverlapHint;

  /// No description provided for @noFreeSlotHint.
  ///
  /// In en, this message translates to:
  /// **'No free slot left that day — try another date.'**
  String get noFreeSlotHint;

  /// No description provided for @freeSlotSuggestion.
  ///
  /// In en, this message translates to:
  /// **'Free slot: {start} – {end} · Tap to use'**
  String freeSlotSuggestion(String start, String end);

  /// No description provided for @overlapDialogTitleOne.
  ///
  /// In en, this message translates to:
  /// **'This overlaps with an event at the same location'**
  String get overlapDialogTitleOne;

  /// No description provided for @overlapDialogTitleMany.
  ///
  /// In en, this message translates to:
  /// **'This overlaps with {count} events at the same location'**
  String overlapDialogTitleMany(int count);

  /// No description provided for @overlapDialogBody.
  ///
  /// In en, this message translates to:
  /// **'You can still save it, but this venue would have two events booked at the same time:'**
  String get overlapDialogBody;

  /// No description provided for @proceedAnyway.
  ///
  /// In en, this message translates to:
  /// **'Proceed anyway'**
  String get proceedAnyway;

  /// No description provided for @savingButton.
  ///
  /// In en, this message translates to:
  /// **'Saving...'**
  String get savingButton;

  /// No description provided for @saveChangesButton.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get saveChangesButton;

  /// No description provided for @saveEventButton.
  ///
  /// In en, this message translates to:
  /// **'Save event'**
  String get saveEventButton;

  /// No description provided for @titleLocationRequired.
  ///
  /// In en, this message translates to:
  /// **'Title and location are required.'**
  String get titleLocationRequired;

  /// No description provided for @titleRequired.
  ///
  /// In en, this message translates to:
  /// **'Please enter an event title.'**
  String get titleRequired;

  /// No description provided for @locationOptionalHelper.
  ///
  /// In en, this message translates to:
  /// **'Optional — leave blank if you\'re not sure yet; it will be saved as \"Other\".'**
  String get locationOptionalHelper;

  /// No description provided for @allDayEventLabel.
  ///
  /// In en, this message translates to:
  /// **'All-day event'**
  String get allDayEventLabel;

  /// No description provided for @allDayEventHint.
  ///
  /// In en, this message translates to:
  /// **'No specific start or end time.'**
  String get allDayEventHint;

  /// No description provided for @defaultAllDaySuffix.
  ///
  /// In en, this message translates to:
  /// **'All day (default)'**
  String get defaultAllDaySuffix;

  /// No description provided for @pastDateError.
  ///
  /// In en, this message translates to:
  /// **'Events can\'t be added on a past date.'**
  String get pastDateError;

  /// No description provided for @endAfterStartMultiDay.
  ///
  /// In en, this message translates to:
  /// **'End must be after start.'**
  String get endAfterStartMultiDay;

  /// No description provided for @endAfterStartSingleDay.
  ///
  /// In en, this message translates to:
  /// **'End time must be after start time.'**
  String get endAfterStartSingleDay;

  /// No description provided for @pickGroupError.
  ///
  /// In en, this message translates to:
  /// **'Pick a group for this event — create or join one in the Groups tab.'**
  String get pickGroupError;

  /// No description provided for @saveEventError.
  ///
  /// In en, this message translates to:
  /// **'Could not save the event: {error}'**
  String saveEventError(String error);

  /// No description provided for @perDayScheduleTitle.
  ///
  /// In en, this message translates to:
  /// **'Per-day schedule'**
  String get perDayScheduleTitle;

  /// No description provided for @perDayScheduleHint.
  ///
  /// In en, this message translates to:
  /// **'Every day uses the default time above unless you customize it — e.g. a full day on day 1, just a few hours on day 2.'**
  String get perDayScheduleHint;

  /// No description provided for @defaultTimeRangeSuffix.
  ///
  /// In en, this message translates to:
  /// **'{start} – {end} (default)'**
  String defaultTimeRangeSuffix(String start, String end);

  /// No description provided for @timeRange.
  ///
  /// In en, this message translates to:
  /// **'{start} – {end}'**
  String timeRange(String start, String end);

  /// No description provided for @resetButton.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get resetButton;

  /// No description provided for @allDayButton.
  ///
  /// In en, this message translates to:
  /// **'All day'**
  String get allDayButton;

  /// No description provided for @customizeButton.
  ///
  /// In en, this message translates to:
  /// **'Customize'**
  String get customizeButton;

  /// No description provided for @securityTile.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get securityTile;

  /// No description provided for @securityTileCaption.
  ///
  /// In en, this message translates to:
  /// **'Change your email and password'**
  String get securityTileCaption;

  /// No description provided for @securityTitle.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get securityTitle;

  /// No description provided for @securitySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Manage your sign-in email and password.'**
  String get securitySubtitle;

  /// No description provided for @securityEmailSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get securityEmailSectionTitle;

  /// No description provided for @securityCurrentEmail.
  ///
  /// In en, this message translates to:
  /// **'Current: {email}'**
  String securityCurrentEmail(String email);

  /// No description provided for @newEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'New email'**
  String get newEmailLabel;

  /// No description provided for @updateEmailButton.
  ///
  /// In en, this message translates to:
  /// **'Update email'**
  String get updateEmailButton;

  /// No description provided for @updatingButton.
  ///
  /// In en, this message translates to:
  /// **'Updating...'**
  String get updatingButton;

  /// No description provided for @invalidEmailError.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid email address.'**
  String get invalidEmailError;

  /// No description provided for @sameEmailError.
  ///
  /// In en, this message translates to:
  /// **'That\'s already your current email.'**
  String get sameEmailError;

  /// No description provided for @emailUpdateSuccess.
  ///
  /// In en, this message translates to:
  /// **'Check your new email address for a confirmation link — the change takes effect once you click it.'**
  String get emailUpdateSuccess;

  /// No description provided for @updateEmailError.
  ///
  /// In en, this message translates to:
  /// **'Could not update email: {error}'**
  String updateEmailError(String error);

  /// No description provided for @securityPasswordSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get securityPasswordSectionTitle;

  /// No description provided for @newPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'New password'**
  String get newPasswordLabel;

  /// No description provided for @confirmNewPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Confirm new password'**
  String get confirmNewPasswordLabel;

  /// No description provided for @showPasswordTooltip.
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get showPasswordTooltip;

  /// No description provided for @hidePasswordTooltip.
  ///
  /// In en, this message translates to:
  /// **'Hide password'**
  String get hidePasswordTooltip;

  /// No description provided for @updatePasswordButton.
  ///
  /// In en, this message translates to:
  /// **'Update password'**
  String get updatePasswordButton;

  /// No description provided for @passwordTooShortError.
  ///
  /// In en, this message translates to:
  /// **'Password must be at least 6 characters.'**
  String get passwordTooShortError;

  /// No description provided for @passwordMismatchError.
  ///
  /// In en, this message translates to:
  /// **'Passwords do not match.'**
  String get passwordMismatchError;

  /// No description provided for @passwordUpdateSuccess.
  ///
  /// In en, this message translates to:
  /// **'Password updated.'**
  String get passwordUpdateSuccess;

  /// No description provided for @updatePasswordError.
  ///
  /// In en, this message translates to:
  /// **'Could not update password: {error}'**
  String updatePasswordError(String error);

  /// No description provided for @createGroupTitle.
  ///
  /// In en, this message translates to:
  /// **'Create a group'**
  String get createGroupTitle;

  /// No description provided for @createGroupSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Set up a space to share events with a specific circle of people.'**
  String get createGroupSubtitle;

  /// No description provided for @howGroupsWorkTitle.
  ///
  /// In en, this message translates to:
  /// **'How groups work'**
  String get howGroupsWorkTitle;

  /// No description provided for @howGroupsWorkBody.
  ///
  /// In en, this message translates to:
  /// **'A group is like a group chat for a specific circle — your purok, an office, a league. Everyone who joins sees every \"Group\" event posted here, and only members see them. Once you create it, you get a 6-character code to share so others can join — and you can manage who\'s in it from the group\'s member list afterward.'**
  String get howGroupsWorkBody;

  /// No description provided for @groupNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Group name'**
  String get groupNameLabel;

  /// No description provided for @groupNameHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Purok 3 Updates'**
  String get groupNameHint;

  /// No description provided for @privateGroupLabel.
  ///
  /// In en, this message translates to:
  /// **'Private group'**
  String get privateGroupLabel;

  /// No description provided for @privateGroupHint.
  ///
  /// In en, this message translates to:
  /// **'Hidden from search — people need your code, and you approve who joins. Good for smaller or more sensitive groups.'**
  String get privateGroupHint;

  /// No description provided for @creatingButton.
  ///
  /// In en, this message translates to:
  /// **'Creating...'**
  String get creatingButton;

  /// No description provided for @createGroupButton.
  ///
  /// In en, this message translates to:
  /// **'Create group'**
  String get createGroupButton;

  /// No description provided for @enterGroupNameError.
  ///
  /// In en, this message translates to:
  /// **'Enter a group name first.'**
  String get enterGroupNameError;

  /// No description provided for @createGroupError.
  ///
  /// In en, this message translates to:
  /// **'Could not create the group. Please try again.'**
  String get createGroupError;

  /// No description provided for @joinWithCodeTitle.
  ///
  /// In en, this message translates to:
  /// **'Join with a code'**
  String get joinWithCodeTitle;

  /// No description provided for @joinWithCodeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Have an invite code? Use it to join that group.'**
  String get joinWithCodeSubtitle;

  /// No description provided for @howJoiningWorksTitle.
  ///
  /// In en, this message translates to:
  /// **'How joining works'**
  String get howJoiningWorksTitle;

  /// No description provided for @howJoiningWorksBody.
  ///
  /// In en, this message translates to:
  /// **'Ask whoever created the group for their 6-character code or QR — both are shown on the group\'s member page. Scanning or entering it here works for private groups too: instead of joining instantly, it sends a request the group\'s admin approves.'**
  String get howJoiningWorksBody;

  /// No description provided for @groupCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Group code'**
  String get groupCodeLabel;

  /// No description provided for @groupCodeHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. QXK2P9'**
  String get groupCodeHint;

  /// No description provided for @joiningButton.
  ///
  /// In en, this message translates to:
  /// **'Joining...'**
  String get joiningButton;

  /// No description provided for @joinGroupButton.
  ///
  /// In en, this message translates to:
  /// **'Join group'**
  String get joinGroupButton;

  /// No description provided for @enterCodeError.
  ///
  /// In en, this message translates to:
  /// **'Enter a group code first.'**
  String get enterCodeError;

  /// No description provided for @joinGroupError.
  ///
  /// In en, this message translates to:
  /// **'Could not join. Check the code and try again.'**
  String get joinGroupError;

  /// No description provided for @scanQrButton.
  ///
  /// In en, this message translates to:
  /// **'Scan QR code'**
  String get scanQrButton;

  /// No description provided for @orTypeCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'or type the code'**
  String get orTypeCodeLabel;

  /// No description provided for @scanQrTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan group QR'**
  String get scanQrTitle;

  /// No description provided for @scanQrHint.
  ///
  /// In en, this message translates to:
  /// **'Point the camera at the group\'s QR code. It joins as soon as the code is read.'**
  String get scanQrHint;

  /// No description provided for @scanQrFromImage.
  ///
  /// In en, this message translates to:
  /// **'Choose a QR image'**
  String get scanQrFromImage;

  /// No description provided for @qrNotGroupCode.
  ///
  /// In en, this message translates to:
  /// **'That QR code isn\'t a group invite.'**
  String get qrNotGroupCode;

  /// No description provided for @qrNotFoundInImage.
  ///
  /// In en, this message translates to:
  /// **'No QR code found in that picture.'**
  String get qrNotFoundInImage;

  /// No description provided for @shareQrButton.
  ///
  /// In en, this message translates to:
  /// **'Share QR'**
  String get shareQrButton;

  /// No description provided for @groupQrCardInstructions.
  ///
  /// In en, this message translates to:
  /// **'Scan in eBongabong Calendar: Groups → Join a code → Scan QR code'**
  String get groupQrCardInstructions;

  /// No description provided for @shareGroupQrText.
  ///
  /// In en, this message translates to:
  /// **'Join \"{groupName}\" on eBongabong Calendar. Scan the QR code, or enter code {code} under Groups → Join a code.'**
  String shareGroupQrText(String groupName, String code);

  /// No description provided for @couldNotShareQrError.
  ///
  /// In en, this message translates to:
  /// **'Could not share the QR code. Please try again.'**
  String get couldNotShareQrError;

  /// No description provided for @couldNotLoadMembersError.
  ///
  /// In en, this message translates to:
  /// **'Could not load members. Please try again.'**
  String get couldNotLoadMembersError;

  /// No description provided for @promotedToAdminMessage.
  ///
  /// In en, this message translates to:
  /// **'{name} is now an admin.'**
  String promotedToAdminMessage(String name);

  /// No description provided for @couldNotPromoteError.
  ///
  /// In en, this message translates to:
  /// **'Could not promote this member. Please try again.'**
  String get couldNotPromoteError;

  /// No description provided for @removeMemberTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}?'**
  String removeMemberTitle(String name);

  /// No description provided for @removeMemberBody.
  ///
  /// In en, this message translates to:
  /// **'They will lose access to this group\'s events until they rejoin with the code.'**
  String get removeMemberBody;

  /// No description provided for @removeButton.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get removeButton;

  /// No description provided for @removedMemberMessage.
  ///
  /// In en, this message translates to:
  /// **'Removed {name}.'**
  String removedMemberMessage(String name);

  /// No description provided for @couldNotRemoveError.
  ///
  /// In en, this message translates to:
  /// **'Could not remove this member. Please try again.'**
  String get couldNotRemoveError;

  /// No description provided for @verifiedGroupMarked.
  ///
  /// In en, this message translates to:
  /// **'Marked as an official group.'**
  String get verifiedGroupMarked;

  /// No description provided for @verifiedGroupUnmarked.
  ///
  /// In en, this message translates to:
  /// **'Removed the official mark.'**
  String get verifiedGroupUnmarked;

  /// No description provided for @couldNotUpdateGroupError.
  ///
  /// In en, this message translates to:
  /// **'Could not update this group. Please try again.'**
  String get couldNotUpdateGroupError;

  /// No description provided for @noOtherMembersError.
  ///
  /// In en, this message translates to:
  /// **'No other members to transfer ownership to.'**
  String get noOtherMembersError;

  /// No description provided for @transferOwnershipToTitle.
  ///
  /// In en, this message translates to:
  /// **'Transfer ownership to...'**
  String get transferOwnershipToTitle;

  /// No description provided for @makeOwnerTitle.
  ///
  /// In en, this message translates to:
  /// **'Make {name} the owner?'**
  String makeOwnerTitle(String name);

  /// No description provided for @makeOwnerBody.
  ///
  /// In en, this message translates to:
  /// **'They will be able to delete this group and remove fellow admins — privileges only the owner has. This cannot be undone by you afterward.'**
  String get makeOwnerBody;

  /// No description provided for @transferButton.
  ///
  /// In en, this message translates to:
  /// **'Transfer'**
  String get transferButton;

  /// No description provided for @ownershipTransferredMessage.
  ///
  /// In en, this message translates to:
  /// **'{name} is now the owner.'**
  String ownershipTransferredMessage(String name);

  /// No description provided for @couldNotTransferError.
  ///
  /// In en, this message translates to:
  /// **'Could not transfer ownership. Please try again.'**
  String get couldNotTransferError;

  /// No description provided for @copyCodeTooltip.
  ///
  /// In en, this message translates to:
  /// **'Copy code'**
  String get copyCodeTooltip;

  /// No description provided for @codeCopiedMessage.
  ///
  /// In en, this message translates to:
  /// **'Code {code} copied.'**
  String codeCopiedMessage(String code);

  /// No description provided for @verifiedOfficialGroup.
  ///
  /// In en, this message translates to:
  /// **'Verified official group'**
  String get verifiedOfficialGroup;

  /// No description provided for @notVerified.
  ///
  /// In en, this message translates to:
  /// **'Not verified'**
  String get notVerified;

  /// No description provided for @removeMarkButton.
  ///
  /// In en, this message translates to:
  /// **'Remove mark'**
  String get removeMarkButton;

  /// No description provided for @markAsOfficialButton.
  ///
  /// In en, this message translates to:
  /// **'Mark as official'**
  String get markAsOfficialButton;

  /// No description provided for @staffTurnoverHint.
  ///
  /// In en, this message translates to:
  /// **'Staff turnover? Hand this group\'s owner-only privileges to another member.'**
  String get staffTurnoverHint;

  /// No description provided for @transferOwnershipButton.
  ///
  /// In en, this message translates to:
  /// **'Transfer ownership'**
  String get transferOwnershipButton;

  /// No description provided for @invitePeopleTitle.
  ///
  /// In en, this message translates to:
  /// **'Invite people'**
  String get invitePeopleTitle;

  /// No description provided for @invitePeopleBody.
  ///
  /// In en, this message translates to:
  /// **'There\'s no user directory to add people from directly — share this code or its QR instead. Anyone who enters or scans it {action}.'**
  String invitePeopleBody(String action);

  /// No description provided for @joinsInstantlyAction.
  ///
  /// In en, this message translates to:
  /// **'joins instantly'**
  String get joinsInstantlyAction;

  /// No description provided for @sendsJoinRequestAction.
  ///
  /// In en, this message translates to:
  /// **'sends a request you approve'**
  String get sendsJoinRequestAction;

  /// No description provided for @searchMembersLabel.
  ///
  /// In en, this message translates to:
  /// **'Search members'**
  String get searchMembersLabel;

  /// No description provided for @searchMembersHint.
  ///
  /// In en, this message translates to:
  /// **'Type a name'**
  String get searchMembersHint;

  /// No description provided for @membersHeader.
  ///
  /// In en, this message translates to:
  /// **'Members'**
  String get membersHeader;

  /// No description provided for @noMembersYet.
  ///
  /// In en, this message translates to:
  /// **'No members yet.'**
  String get noMembersYet;

  /// No description provided for @noMembersMatch.
  ///
  /// In en, this message translates to:
  /// **'No members match \"{query}\".'**
  String noMembersMatch(String query);

  /// No description provided for @adminBadge.
  ///
  /// In en, this message translates to:
  /// **'Admin'**
  String get adminBadge;

  /// No description provided for @joinedDatePrefix.
  ///
  /// In en, this message translates to:
  /// **'Joined {date}'**
  String joinedDatePrefix(String date);

  /// No description provided for @promoteToAdminMenuItem.
  ///
  /// In en, this message translates to:
  /// **'Promote to admin'**
  String get promoteToAdminMenuItem;

  /// No description provided for @removeFromGroupMenuItem.
  ///
  /// In en, this message translates to:
  /// **'Remove from group'**
  String get removeFromGroupMenuItem;

  /// No description provided for @memberYouSuffix.
  ///
  /// In en, this message translates to:
  /// **'{name} (You)'**
  String memberYouSuffix(String name);

  /// No description provided for @aboutSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Version info and what\'s new.'**
  String get aboutSubtitle;

  /// No description provided for @shareAppSection.
  ///
  /// In en, this message translates to:
  /// **'Share app'**
  String get shareAppSection;

  /// No description provided for @shareAppHint.
  ///
  /// In en, this message translates to:
  /// **'Scan the QR code or share the link so others can install eBongabong Calendar.'**
  String get shareAppHint;

  /// No description provided for @shareDownloadLinkButton.
  ///
  /// In en, this message translates to:
  /// **'Share download link'**
  String get shareDownloadLinkButton;

  /// No description provided for @updatesSection.
  ///
  /// In en, this message translates to:
  /// **'Updates'**
  String get updatesSection;

  /// No description provided for @updateCheckingUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Update checking isn\'t available on this build.'**
  String get updateCheckingUnavailable;

  /// No description provided for @versionAvailable.
  ///
  /// In en, this message translates to:
  /// **'Version {version} is available.'**
  String versionAvailable(String version);

  /// No description provided for @updateNowButton.
  ///
  /// In en, this message translates to:
  /// **'Update now'**
  String get updateNowButton;

  /// No description provided for @upToDateMessage.
  ///
  /// In en, this message translates to:
  /// **'You\'re up to date.'**
  String get upToDateMessage;

  /// No description provided for @checkForUpdatesButton.
  ///
  /// In en, this message translates to:
  /// **'Check for updates'**
  String get checkForUpdatesButton;

  /// No description provided for @checkUpdateError.
  ///
  /// In en, this message translates to:
  /// **'Could not check for updates right now.'**
  String get checkUpdateError;

  /// No description provided for @openUpdateLinkError.
  ///
  /// In en, this message translates to:
  /// **'Could not open the update link.'**
  String get openUpdateLinkError;

  /// No description provided for @loadingVersion.
  ///
  /// In en, this message translates to:
  /// **'Loading version…'**
  String get loadingVersion;

  /// No description provided for @versionLabel.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String versionLabel(String version);

  /// No description provided for @whatsNewInVersion.
  ///
  /// In en, this message translates to:
  /// **'What\'s new in {version}'**
  String whatsNewInVersion(String version);

  /// No description provided for @profilePictureTitle.
  ///
  /// In en, this message translates to:
  /// **'Profile Picture'**
  String get profilePictureTitle;

  /// No description provided for @profilePictureSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Upload your own photo, or pick a picture — it saves right away.'**
  String get profilePictureSubtitle;

  /// No description provided for @couldNotSaveAvatarError.
  ///
  /// In en, this message translates to:
  /// **'Could not save your profile picture. Please try again.'**
  String get couldNotSaveAvatarError;

  /// No description provided for @avatarCategoryAnime.
  ///
  /// In en, this message translates to:
  /// **'Anime'**
  String get avatarCategoryAnime;

  /// No description provided for @avatarCategoryAnimal.
  ///
  /// In en, this message translates to:
  /// **'Animal'**
  String get avatarCategoryAnimal;

  /// No description provided for @avatarCategoryPerson.
  ///
  /// In en, this message translates to:
  /// **'Person'**
  String get avatarCategoryPerson;

  /// No description provided for @requiresApprovalLabel.
  ///
  /// In en, this message translates to:
  /// **'Require approval to join'**
  String get requiresApprovalLabel;

  /// No description provided for @requiresApprovalHint.
  ///
  /// In en, this message translates to:
  /// **'New members must be accepted by an admin before they can see this group\'s events.'**
  String get requiresApprovalHint;

  /// No description provided for @joinPolicyOpen.
  ///
  /// In en, this message translates to:
  /// **'Anyone with access can join instantly'**
  String get joinPolicyOpen;

  /// No description provided for @joinPolicyApprovalRequired.
  ///
  /// In en, this message translates to:
  /// **'New members need approval'**
  String get joinPolicyApprovalRequired;

  /// No description provided for @requireApprovalButton.
  ///
  /// In en, this message translates to:
  /// **'Require approval'**
  String get requireApprovalButton;

  /// No description provided for @allowInstantJoinButton.
  ///
  /// In en, this message translates to:
  /// **'Allow instant join'**
  String get allowInstantJoinButton;

  /// No description provided for @requireApprovalEnabledMessage.
  ///
  /// In en, this message translates to:
  /// **'New members must now be approved to join.'**
  String get requireApprovalEnabledMessage;

  /// No description provided for @requireApprovalDisabledMessage.
  ///
  /// In en, this message translates to:
  /// **'Anyone can now join instantly.'**
  String get requireApprovalDisabledMessage;

  /// No description provided for @couldNotUpdateJoinSettingError.
  ///
  /// In en, this message translates to:
  /// **'Could not update this group\'s join settings. Please try again.'**
  String get couldNotUpdateJoinSettingError;

  /// No description provided for @renameGroupButton.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get renameGroupButton;

  /// No description provided for @renameGroupTitle.
  ///
  /// In en, this message translates to:
  /// **'Rename group'**
  String get renameGroupTitle;

  /// No description provided for @renameGroupHint.
  ///
  /// In en, this message translates to:
  /// **'Admins can change this group\'s name. Existing events will show the new name too.'**
  String get renameGroupHint;

  /// No description provided for @groupRenamedMessage.
  ///
  /// In en, this message translates to:
  /// **'Group renamed to \"{name}\".'**
  String groupRenamedMessage(String name);

  /// No description provided for @couldNotRenameGroupError.
  ///
  /// In en, this message translates to:
  /// **'Could not rename this group. Please try again.'**
  String get couldNotRenameGroupError;

  /// No description provided for @requestToJoinButton.
  ///
  /// In en, this message translates to:
  /// **'Request to join'**
  String get requestToJoinButton;

  /// No description provided for @approvalRequiredTag.
  ///
  /// In en, this message translates to:
  /// **'Approval required'**
  String get approvalRequiredTag;

  /// No description provided for @joinedGroupMessage.
  ///
  /// In en, this message translates to:
  /// **'You joined \"{name}\".'**
  String joinedGroupMessage(String name);

  /// No description provided for @joinRequestSentMessage.
  ///
  /// In en, this message translates to:
  /// **'Request sent — waiting for \"{name}\" to approve you.'**
  String joinRequestSentMessage(String name);

  /// No description provided for @alreadyInGroupMessage.
  ///
  /// In en, this message translates to:
  /// **'You\'re already in \"{name}\".'**
  String alreadyInGroupMessage(String name);

  /// No description provided for @groupCreatedApprovalMessage.
  ///
  /// In en, this message translates to:
  /// **'Created \"{name}\". Code {code} lets people request to join — you approve who gets in.'**
  String groupCreatedApprovalMessage(String name, String code);

  /// No description provided for @groupCreatedOpenMessage.
  ///
  /// In en, this message translates to:
  /// **'Created \"{name}\". Share code {code} so others can join instantly.'**
  String groupCreatedOpenMessage(String name, String code);

  /// No description provided for @groupCreatedPrivateNote.
  ///
  /// In en, this message translates to:
  /// **'It won\'t show up in search — only people with the code can find it.'**
  String get groupCreatedPrivateNote;

  /// No description provided for @couldNotJoinGroupError.
  ///
  /// In en, this message translates to:
  /// **'Could not join the group. Please try again.'**
  String get couldNotJoinGroupError;

  /// No description provided for @onlyLguCanCreateGroupError.
  ///
  /// In en, this message translates to:
  /// **'Only verified LGU members can create a group. You can still join one by searching its name or entering a code.'**
  String get onlyLguCanCreateGroupError;

  /// No description provided for @deleteGroupButton.
  ///
  /// In en, this message translates to:
  /// **'Delete group'**
  String get deleteGroupButton;

  /// No description provided for @deleteGroupHint.
  ///
  /// In en, this message translates to:
  /// **'Permanently delete this group and remove all its members. Events already posted here stay, but lose their group association.'**
  String get deleteGroupHint;

  /// No description provided for @deleteGroupConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete \"{name}\"?'**
  String deleteGroupConfirmTitle(String name);

  /// No description provided for @deleteGroupConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This permanently deletes the group and removes all its members. Events already posted here stay, but lose their group association. This cannot be undone.'**
  String get deleteGroupConfirmBody;

  /// No description provided for @couldNotDeleteGroupError.
  ///
  /// In en, this message translates to:
  /// **'Could not delete the group. Please try again.'**
  String get couldNotDeleteGroupError;

  /// No description provided for @groupDeletedMessage.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" was deleted.'**
  String groupDeletedMessage(String name);

  /// No description provided for @enableKioskModeButton.
  ///
  /// In en, this message translates to:
  /// **'Enable Kiosk Mode'**
  String get enableKioskModeButton;

  /// No description provided for @exitKioskModeButton.
  ///
  /// In en, this message translates to:
  /// **'Exit Kiosk Mode'**
  String get exitKioskModeButton;

  /// No description provided for @kioskExitPasscodeTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter Passcode'**
  String get kioskExitPasscodeTitle;

  /// No description provided for @kioskExitPasscodeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Enter the 4-digit passcode to exit Kiosk Mode.'**
  String get kioskExitPasscodeSubtitle;

  /// No description provided for @kioskExitPasscodeWrong.
  ///
  /// In en, this message translates to:
  /// **'Incorrect passcode. Try again.'**
  String get kioskExitPasscodeWrong;

  /// No description provided for @kioskPasscodeSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Kiosk Passcode'**
  String get kioskPasscodeSectionTitle;

  /// No description provided for @kioskPasscodeSectionSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Used to exit Kiosk Mode on this account\'s devices.'**
  String get kioskPasscodeSectionSubtitle;

  /// No description provided for @kioskPasscodeCurrentLabel.
  ///
  /// In en, this message translates to:
  /// **'Current passcode'**
  String get kioskPasscodeCurrentLabel;

  /// No description provided for @kioskPasscodeNewLabel.
  ///
  /// In en, this message translates to:
  /// **'New passcode'**
  String get kioskPasscodeNewLabel;

  /// No description provided for @kioskPasscodeConfirmLabel.
  ///
  /// In en, this message translates to:
  /// **'Confirm new passcode'**
  String get kioskPasscodeConfirmLabel;

  /// No description provided for @kioskPasscodeUpdateButton.
  ///
  /// In en, this message translates to:
  /// **'Update Passcode'**
  String get kioskPasscodeUpdateButton;

  /// No description provided for @kioskPasscodeMismatch.
  ///
  /// In en, this message translates to:
  /// **'Passcodes do not match.'**
  String get kioskPasscodeMismatch;

  /// No description provided for @kioskPasscodeInvalidLength.
  ///
  /// In en, this message translates to:
  /// **'Passcode must be exactly 4 digits.'**
  String get kioskPasscodeInvalidLength;

  /// No description provided for @kioskPasscodeUpdateSuccess.
  ///
  /// In en, this message translates to:
  /// **'Passcode updated.'**
  String get kioskPasscodeUpdateSuccess;

  /// No description provided for @aboutThisAppSection.
  ///
  /// In en, this message translates to:
  /// **'About This App'**
  String get aboutThisAppSection;

  /// No description provided for @aboutThisAppBody.
  ///
  /// In en, this message translates to:
  /// **'eBongabong Calendar is the official community events app of the Municipality of Bongabong, Philippines — built to keep residents informed about barangay activities, government announcements, and community gatherings, all in one place.'**
  String get aboutThisAppBody;

  /// No description provided for @aboutThisAppFeaturesIntro.
  ///
  /// In en, this message translates to:
  /// **'With eBongabong Calendar, you can:'**
  String get aboutThisAppFeaturesIntro;

  /// No description provided for @aboutFeaturePublicEvents.
  ///
  /// In en, this message translates to:
  /// **'See public announcements and events posted by the LGU'**
  String get aboutFeaturePublicEvents;

  /// No description provided for @aboutFeatureGroups.
  ///
  /// In en, this message translates to:
  /// **'Join groups for your barangay, office, or organization to see events shared just with that circle'**
  String get aboutFeatureGroups;

  /// No description provided for @aboutFeaturePersonal.
  ///
  /// In en, this message translates to:
  /// **'Keep personal reminders and notes only you can see'**
  String get aboutFeaturePersonal;

  /// No description provided for @aboutFeatureNotifications.
  ///
  /// In en, this message translates to:
  /// **'Get notified the moment a new event is posted, and set a reminder before it starts'**
  String get aboutFeatureNotifications;

  /// No description provided for @aboutFeatureLanguage.
  ///
  /// In en, this message translates to:
  /// **'Switch between English and Filipino anytime'**
  String get aboutFeatureLanguage;

  /// No description provided for @aboutFeatureDisplay.
  ///
  /// In en, this message translates to:
  /// **'Adjust the display size for phones, tablets, or a public kiosk screen'**
  String get aboutFeatureDisplay;

  /// No description provided for @faqTile.
  ///
  /// In en, this message translates to:
  /// **'Frequently Asked Questions'**
  String get faqTile;

  /// No description provided for @faqTileCaption.
  ///
  /// In en, this message translates to:
  /// **'Common questions about using the app'**
  String get faqTileCaption;

  /// No description provided for @faqPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Frequently Asked Questions'**
  String get faqPageTitle;

  /// No description provided for @faqPageSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Answers to common questions about eBongabong Calendar. Tap a question to expand it.'**
  String get faqPageSubtitle;

  /// No description provided for @faqQ1.
  ///
  /// In en, this message translates to:
  /// **'What\'s the difference between Public, Group, and Personal events?'**
  String get faqQ1;

  /// No description provided for @faqA1.
  ///
  /// In en, this message translates to:
  /// **'Public events are official barangay-wide announcements posted only by the app\'s administrators — everyone using the app can see them. Group events are shared just with the members of a specific group, like your barangay office or a club — only members see them. Personal events are private notes only you can see, for your own reminders.'**
  String get faqA1;

  /// No description provided for @faqQ2.
  ///
  /// In en, this message translates to:
  /// **'How do I join a group?'**
  String get faqQ2;

  /// No description provided for @faqA2.
  ///
  /// In en, this message translates to:
  /// **'From the Groups tab, tap the search icon to browse public groups, or enter a 6-character invite code if you have one. Public groups let you join instantly, or send a request if the group requires approval; private groups always require the code.'**
  String get faqA2;

  /// No description provided for @faqQ3.
  ///
  /// In en, this message translates to:
  /// **'How do I create a group?'**
  String get faqQ3;

  /// No description provided for @faqA3.
  ///
  /// In en, this message translates to:
  /// **'Group creation is limited to verified LGU members and administrators. If you\'re a citizen, ask your barangay office about applying for LGU access from the Groups tab.'**
  String get faqA3;

  /// No description provided for @faqQ4.
  ///
  /// In en, this message translates to:
  /// **'Why can\'t I post a Public event?'**
  String get faqQ4;

  /// No description provided for @faqA4.
  ///
  /// In en, this message translates to:
  /// **'Public events reach the entire community, so only administrators can post them — this keeps official barangay-wide announcements from getting lost among community events. LGU members can still post Group events to their own group\'s members.'**
  String get faqA4;

  /// No description provided for @faqQ5.
  ///
  /// In en, this message translates to:
  /// **'How do event reminders work?'**
  String get faqQ5;

  /// No description provided for @faqA5.
  ///
  /// In en, this message translates to:
  /// **'In Settings, under Notifications, choose when you\'d like to be reminded — 1 hour or 1 day before an event starts. You\'ll get a notification for every event you can already see: public events, your groups\' events, and your own personal events.'**
  String get faqA5;

  /// No description provided for @faqQ6.
  ///
  /// In en, this message translates to:
  /// **'How do I switch the app to Filipino?'**
  String get faqQ6;

  /// No description provided for @faqA6.
  ///
  /// In en, this message translates to:
  /// **'Open Settings and tap Language, then choose Filipino or English. It takes effect immediately and is remembered on every device you sign in on.'**
  String get faqA6;

  /// No description provided for @faqQ7.
  ///
  /// In en, this message translates to:
  /// **'What is Kiosk Mode?'**
  String get faqQ7;

  /// No description provided for @faqA7.
  ///
  /// In en, this message translates to:
  /// **'Kiosk Mode turns the app into a full-screen, read-only calendar display — no menu, no Add Event button — meant for an unattended public screen, like one at the barangay hall. Only an account the superadmin has designated as a kiosk account can turn it on, from a button at the top of the Calendar tab.'**
  String get faqA7;

  /// No description provided for @faqQ8.
  ///
  /// In en, this message translates to:
  /// **'How do I become a verified LGU member?'**
  String get faqQ8;

  /// No description provided for @faqA8.
  ///
  /// In en, this message translates to:
  /// **'From the Groups tab or the LGU admin portal, submit an application with your office or department. A superadmin will review and approve it — once approved, you can create groups and post Group events.'**
  String get faqA8;

  /// No description provided for @faqQ9.
  ///
  /// In en, this message translates to:
  /// **'Is my information private?'**
  String get faqQ9;

  /// No description provided for @faqA9.
  ///
  /// In en, this message translates to:
  /// **'Your profile is only visible to you unless you choose to share it, such as by joining a group. See the Privacy Policy in Settings for full details on what\'s collected and how it\'s used.'**
  String get faqA9;

  /// No description provided for @privacyPolicyTile.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get privacyPolicyTile;

  /// No description provided for @privacyPolicyTileCaption.
  ///
  /// In en, this message translates to:
  /// **'What we collect and how it\'s used'**
  String get privacyPolicyTileCaption;

  /// No description provided for @privacyPolicyTitle.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get privacyPolicyTitle;

  /// No description provided for @privacyPolicySubtitle.
  ///
  /// In en, this message translates to:
  /// **'How eBongabong Calendar handles your information.'**
  String get privacyPolicySubtitle;

  /// No description provided for @privacyIntro.
  ///
  /// In en, this message translates to:
  /// **'This Privacy Policy explains what information eBongabong Calendar collects, how it\'s used, and who can see it. It applies to everyone who uses the app, whether you\'re a resident, an LGU member, or an administrator.'**
  String get privacyIntro;

  /// No description provided for @privacyCollectHeading.
  ///
  /// In en, this message translates to:
  /// **'Information We Collect'**
  String get privacyCollectHeading;

  /// No description provided for @privacyCollectBody.
  ///
  /// In en, this message translates to:
  /// **'When you create an account, we collect your email address and the details you choose to add to your profile — display name, department, phone number, address, a short bio, and a profile picture: either one of the app\'s preset pictures, or a photo you choose from your device\'s gallery (the app only reads the one photo you pick, and never uses your camera). Uploaded photos and files you attach to events are stored on the municipality\'s own web server. We also store the events, groups, and preferences (language, theme, display size, calendar view, reminders) you set up while using the app.'**
  String get privacyCollectBody;

  /// No description provided for @privacyUseHeading.
  ///
  /// In en, this message translates to:
  /// **'How We Use Your Information'**
  String get privacyUseHeading;

  /// No description provided for @privacyUseBody.
  ///
  /// In en, this message translates to:
  /// **'Your information is used only to run the app\'s own features: showing you relevant events, letting you join and manage groups, remembering your display and language preferences across devices, and sending the notifications you\'ve asked for. We don\'t use your information for advertising, and we don\'t sell it to anyone.'**
  String get privacyUseBody;

  /// No description provided for @privacyVisibilityHeading.
  ///
  /// In en, this message translates to:
  /// **'Who Can See Your Information'**
  String get privacyVisibilityHeading;

  /// No description provided for @privacyVisibilityBody.
  ///
  /// In en, this message translates to:
  /// **'Your profile details are visible only to you. If you join a group, that group\'s other members can see your display name and profile picture in the member list. Your profile picture also appears next to events you post and messages you write, and is reachable by its web link. You can replace or remove an uploaded photo at any time, and the superadmin can remove one that breaks community rules. Events follow their own visibility: Public events are visible to everyone, Group events only to that group\'s members, and Personal events only to you. Messages you post in an event\'s chat — along with your display name and profile picture — are visible to everyone who can see that event.'**
  String get privacyVisibilityBody;

  /// No description provided for @privacyThirdPartyHeading.
  ///
  /// In en, this message translates to:
  /// **'Third-Party Services'**
  String get privacyThirdPartyHeading;

  /// No description provided for @privacyThirdPartyBody.
  ///
  /// In en, this message translates to:
  /// **'The app is built on Supabase, which hosts our database and handles sign-in, and Firebase Cloud Messaging, which delivers push notifications on Android. Both encrypt data in transit, and Supabase encrypts data at rest. These providers process data only to help the app function — they don\'t have their own separate use for it.'**
  String get privacyThirdPartyBody;

  /// No description provided for @privacyRetentionHeading.
  ///
  /// In en, this message translates to:
  /// **'Your Choices'**
  String get privacyRetentionHeading;

  /// No description provided for @privacyRetentionBody.
  ///
  /// In en, this message translates to:
  /// **'You can edit or remove most of your profile details, delete events and groups you created, and change your notification and language preferences at any time from within the app. To request deletion of your account entirely, contact your barangay office or the municipality\'s LGU admin team.'**
  String get privacyRetentionBody;

  /// No description provided for @privacyChildrenHeading.
  ///
  /// In en, this message translates to:
  /// **'Children\'s Privacy'**
  String get privacyChildrenHeading;

  /// No description provided for @privacyChildrenBody.
  ///
  /// In en, this message translates to:
  /// **'eBongabong Calendar is intended for general community use and isn\'t specifically directed at children. If you believe a child has provided personal information without appropriate consent, please contact your barangay office so it can be removed.'**
  String get privacyChildrenBody;

  /// No description provided for @privacyChangesHeading.
  ///
  /// In en, this message translates to:
  /// **'Changes to This Policy'**
  String get privacyChangesHeading;

  /// No description provided for @privacyChangesBody.
  ///
  /// In en, this message translates to:
  /// **'If this policy changes, the update will be reflected here with a new effective date. Continuing to use the app after a change means you accept the updated policy.'**
  String get privacyChangesBody;

  /// No description provided for @privacyLegalHeading.
  ///
  /// In en, this message translates to:
  /// **'Compliance'**
  String get privacyLegalHeading;

  /// No description provided for @privacyLegalBody.
  ///
  /// In en, this message translates to:
  /// **'This app is operated by the Municipality of Bongabong in line with the Data Privacy Act of 2012 (Republic Act No. 10173). For questions about your data, contact your barangay office or the municipality\'s LGU admin team.'**
  String get privacyLegalBody;

  /// No description provided for @offlineTitle.
  ///
  /// In en, this message translates to:
  /// **'Offline: showing events saved on this device'**
  String get offlineTitle;

  /// No description provided for @offlineLastUpdated.
  ///
  /// In en, this message translates to:
  /// **'Last updated {time}'**
  String offlineLastUpdated(String time);

  /// No description provided for @offlineNoSavedEvents.
  ///
  /// In en, this message translates to:
  /// **'No saved events yet. They\'ll appear once you\'re online.'**
  String get offlineNoSavedEvents;

  /// No description provided for @offlineRetryButton.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get offlineRetryButton;

  /// No description provided for @updateDownloadTitle.
  ///
  /// In en, this message translates to:
  /// **'Updating to version {version}'**
  String updateDownloadTitle(String version);

  /// No description provided for @updateDownloadProgress.
  ///
  /// In en, this message translates to:
  /// **'Downloading… {received} of {total} MB'**
  String updateDownloadProgress(String received, String total);

  /// No description provided for @updateDownloadStarting.
  ///
  /// In en, this message translates to:
  /// **'Downloading…'**
  String get updateDownloadStarting;

  /// No description provided for @updateOpeningInstaller.
  ///
  /// In en, this message translates to:
  /// **'Opening the installer…'**
  String get updateOpeningInstaller;

  /// No description provided for @updateAndroidInstallHint.
  ///
  /// In en, this message translates to:
  /// **'If your phone asks, allow installs from eBongabong Calendar, then tap Update. Your events and settings stay.'**
  String get updateAndroidInstallHint;

  /// No description provided for @updateWindowsInstallHint.
  ///
  /// In en, this message translates to:
  /// **'The app will close, update itself, and open again. Your events and settings stay.'**
  String get updateWindowsInstallHint;

  /// No description provided for @updateDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'The update could not be downloaded. Check your internet connection and try again.'**
  String get updateDownloadFailed;

  /// No description provided for @updateRetryButton.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get updateRetryButton;

  /// No description provided for @updateOpenDownloadPage.
  ///
  /// In en, this message translates to:
  /// **'Download in browser'**
  String get updateOpenDownloadPage;

  /// No description provided for @webPushTitle.
  ///
  /// In en, this message translates to:
  /// **'Notifications on this device'**
  String get webPushTitle;

  /// No description provided for @webPushOffBody.
  ///
  /// In en, this message translates to:
  /// **'Get a notification for new events, reminders and chat messages, even when the app is closed.'**
  String get webPushOffBody;

  /// No description provided for @webPushTurnOn.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get webPushTurnOn;

  /// No description provided for @webPushInstallTitle.
  ///
  /// In en, this message translates to:
  /// **'Get notifications on your iPhone'**
  String get webPushInstallTitle;

  /// No description provided for @webPushInstallBody.
  ///
  /// In en, this message translates to:
  /// **'Add this app to your Home Screen first: tap the Share button, then Add to Home Screen. Open it from the new icon and turn on notifications there.'**
  String get webPushInstallBody;

  /// No description provided for @webPushOnBody.
  ///
  /// In en, this message translates to:
  /// **'This device gets new events, reminders and chat messages.'**
  String get webPushOnBody;

  /// No description provided for @webPushOnSummary.
  ///
  /// In en, this message translates to:
  /// **'On for this device'**
  String get webPushOnSummary;

  /// No description provided for @webPushBlockedBody.
  ///
  /// In en, this message translates to:
  /// **'Notifications are blocked for this app. Allow them in your phone\'s or browser\'s settings, then open the app again.'**
  String get webPushBlockedBody;

  /// No description provided for @webPushFailed.
  ///
  /// In en, this message translates to:
  /// **'Notifications couldn\'t be turned on. Check your internet connection and try again.'**
  String get webPushFailed;

  /// No description provided for @webPushDismiss.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get webPushDismiss;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'fil'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'fil':
      return AppLocalizationsFil();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
