import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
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

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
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
    Locale('zh'),
  ];

  /// No description provided for @photoDayPartial.
  ///
  /// In en, this message translates to:
  /// **'Android has granted access to selected photos only.'**
  String get photoDayPartial;

  /// No description provided for @photoDayDenied.
  ///
  /// In en, this message translates to:
  /// **'Allow photo access in Android to summarize your pictures.'**
  String get photoDayDenied;

  /// No description provided for @photoDayUnavailable.
  ///
  /// In en, this message translates to:
  /// **'I couldn’t read the local photo library.'**
  String get photoDayUnavailable;

  /// No description provided for @photoDayUnclear.
  ///
  /// In en, this message translates to:
  /// **'I couldn’t confidently identify the subjects.'**
  String get photoDayUnclear;

  /// No description provided for @photoDaySummary.
  ///
  /// In en, this message translates to:
  /// **'I found {total, plural, =1{one accessible photo} other{{total} accessible photos}} taken on {date}. I analyzed {analyzed} on this phone.'**
  String photoDaySummary(String date, int total, int analyzed);

  /// No description provided for @photoDayLabel.
  ///
  /// In en, this message translates to:
  /// **'{label} ({count})'**
  String photoDayLabel(String label, int count);

  /// No description provided for @photoDaySubjects.
  ///
  /// In en, this message translates to:
  /// **'Subjects seen in the photos include {subjects}.'**
  String photoDaySubjects(String subjects);

  /// No description provided for @lookupTopic.
  ///
  /// In en, this message translates to:
  /// **'What would you like me to look up?'**
  String get lookupTopic;

  /// No description provided for @lookupOffline.
  ///
  /// In en, this message translates to:
  /// **'The phone is offline, so the search could not run.'**
  String get lookupOffline;

  /// No description provided for @lookupNoApps.
  ///
  /// In en, this message translates to:
  /// **'No matching launcher app was visible on this phone.'**
  String get lookupNoApps;

  /// No description provided for @lookupNoPages.
  ///
  /// In en, this message translates to:
  /// **'The search returned no results.'**
  String get lookupNoPages;

  /// No description provided for @lookupWebFailed.
  ///
  /// In en, this message translates to:
  /// **'The search service did not return usable results.'**
  String get lookupWebFailed;

  /// No description provided for @lookupAppsFailed.
  ///
  /// In en, this message translates to:
  /// **'App information is unavailable on this phone.'**
  String get lookupAppsFailed;

  /// No description provided for @lookupReadOnly.
  ///
  /// In en, this message translates to:
  /// **'That action is unavailable. I can run queries or export the current conversation with your approval.'**
  String get lookupReadOnly;

  /// No description provided for @agentClarify.
  ///
  /// In en, this message translates to:
  /// **'Send up to three queries at a time and spell out each action. For example, ‘Search online for Cubism; show my installed apps.’'**
  String get agentClarify;

  /// No description provided for @agentChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking the request'**
  String get agentChecking;

  /// No description provided for @agentSearching.
  ///
  /// In en, this message translates to:
  /// **'Searching the web'**
  String get agentSearching;

  /// No description provided for @agentReadingApps.
  ///
  /// In en, this message translates to:
  /// **'Checking installed apps'**
  String get agentReadingApps;

  /// No description provided for @agentReadingPhotos.
  ///
  /// In en, this message translates to:
  /// **'Analyzing photos on this phone'**
  String get agentReadingPhotos;

  /// No description provided for @agentStep.
  ///
  /// In en, this message translates to:
  /// **'{action} · {step} of {total}'**
  String agentStep(String action, int step, int total);

  /// No description provided for @agentAppMatches.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{One matching app} other{{count} matching apps}} visible on this phone'**
  String agentAppMatches(int count);

  /// No description provided for @agentWebMatches.
  ///
  /// In en, this message translates to:
  /// **'From the search results'**
  String get agentWebMatches;

  /// No description provided for @chatLinkFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open this link.'**
  String get chatLinkFailed;

  /// No description provided for @agentSearchWeb.
  ///
  /// In en, this message translates to:
  /// **'Search the web'**
  String get agentSearchWeb;

  /// No description provided for @agentInstalledApps.
  ///
  /// In en, this message translates to:
  /// **'Installed apps'**
  String get agentInstalledApps;

  /// No description provided for @agentYesterdayPhotos.
  ///
  /// In en, this message translates to:
  /// **'Yesterday\'s photos'**
  String get agentYesterdayPhotos;

  /// No description provided for @agentSearchPrompt.
  ///
  /// In en, this message translates to:
  /// **'Search online for {query}'**
  String agentSearchPrompt(String query);

  /// No description provided for @agentAppsPrompt.
  ///
  /// In en, this message translates to:
  /// **'Show my installed apps'**
  String get agentAppsPrompt;

  /// No description provided for @agentPhotosPrompt.
  ///
  /// In en, this message translates to:
  /// **'What photos did I take yesterday?'**
  String get agentPhotosPrompt;

  /// No description provided for @agentSearchTopic.
  ///
  /// In en, this message translates to:
  /// **'Search topic'**
  String get agentSearchTopic;

  /// No description provided for @agentExportConversation.
  ///
  /// In en, this message translates to:
  /// **'Export conversation'**
  String get agentExportConversation;

  /// No description provided for @agentExportPrompt.
  ///
  /// In en, this message translates to:
  /// **'Export this conversation'**
  String get agentExportPrompt;

  /// No description provided for @agentExportConfirmation.
  ///
  /// In en, this message translates to:
  /// **'Save the messages from this conversation to a plain-text file at a location you choose?'**
  String get agentExportConfirmation;

  /// No description provided for @agentExportChooseLocation.
  ///
  /// In en, this message translates to:
  /// **'Choose location'**
  String get agentExportChooseLocation;

  /// No description provided for @agentExportEmpty.
  ///
  /// In en, this message translates to:
  /// **'There are no saved messages to export.'**
  String get agentExportEmpty;

  /// No description provided for @agentExportSaved.
  ///
  /// In en, this message translates to:
  /// **'Conversation exported.'**
  String get agentExportSaved;

  /// No description provided for @agentExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the conversation.'**
  String get agentExportFailed;

  /// No description provided for @agentExportYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get agentExportYou;

  /// No description provided for @connectDesktopRuntime.
  ///
  /// In en, this message translates to:
  /// **'Find a model on this computer'**
  String get connectDesktopRuntime;

  /// No description provided for @voiceInterruptions.
  ///
  /// In en, this message translates to:
  /// **'Interrupt by voice'**
  String get voiceInterruptions;

  /// No description provided for @voiceInterruptionsHint.
  ///
  /// In en, this message translates to:
  /// **'Speak over a reply when echo cancellation is active. Takes effect on the next call. Tapping the character keeps playback going.'**
  String get voiceInterruptionsHint;

  /// No description provided for @liveWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Set live wallpaper'**
  String get liveWallpaper;

  /// No description provided for @avatarStage.
  ///
  /// In en, this message translates to:
  /// **'Show character stage'**
  String get avatarStage;

  /// No description provided for @handTouchOne.
  ///
  /// In en, this message translates to:
  /// **'High five! Wait, let’s try that in time with the music.'**
  String get handTouchOne;

  /// No description provided for @handTouchTwo.
  ///
  /// In en, this message translates to:
  /// **'Here, take my hand. Your turn to pick the rhythm.'**
  String get handTouchTwo;

  /// No description provided for @legTouchOne.
  ///
  /// In en, this message translates to:
  /// **'You caught me counting steps. Was that three or four?'**
  String get legTouchOne;

  /// No description provided for @legTouchTwo.
  ///
  /// In en, this message translates to:
  /// **'Left, together, right… Want to lead this time?'**
  String get legTouchTwo;

  /// No description provided for @footTouchOne.
  ///
  /// In en, this message translates to:
  /// **'Tap, tap. Can you guess the song from the beat?'**
  String get footTouchOne;

  /// No description provided for @footTouchTwo.
  ///
  /// In en, this message translates to:
  /// **'These shoes have another dance in them.'**
  String get footTouchTwo;

  /// No description provided for @contactSettings.
  ///
  /// In en, this message translates to:
  /// **'When to get in touch'**
  String get contactSettings;

  /// No description provided for @morningContact.
  ///
  /// In en, this message translates to:
  /// **'Morning! What’s the first thing you’re looking forward to today?'**
  String get morningContact;

  /// No description provided for @eveningContact.
  ///
  /// In en, this message translates to:
  /// **'Before we say goodnight, is there a moment from today you’d like to keep?'**
  String get eveningContact;

  /// No description provided for @meetingContact.
  ///
  /// In en, this message translates to:
  /// **'You mentioned a meeting earlier. Are you out yet?'**
  String get meetingContact;

  /// No description provided for @breakContact.
  ///
  /// In en, this message translates to:
  /// **'How was your break? I’m here whenever you feel like talking.'**
  String get breakContact;

  /// No description provided for @contactEnabled.
  ///
  /// In en, this message translates to:
  /// **'Let this character reach out'**
  String get contactEnabled;

  /// No description provided for @contactTiming.
  ///
  /// In en, this message translates to:
  /// **'Daily greetings'**
  String get contactTiming;

  /// No description provided for @contactMorning.
  ///
  /// In en, this message translates to:
  /// **'Morning'**
  String get contactMorning;

  /// No description provided for @contactNight.
  ///
  /// In en, this message translates to:
  /// **'Evening'**
  String get contactNight;

  /// No description provided for @contactBoth.
  ///
  /// In en, this message translates to:
  /// **'Both'**
  String get contactBoth;

  /// No description provided for @contactQuiet.
  ///
  /// In en, this message translates to:
  /// **'Quiet hours · 22:00–08:00'**
  String get contactQuiet;

  /// No description provided for @contactCalls.
  ///
  /// In en, this message translates to:
  /// **'Include a call invitation'**
  String get contactCalls;

  /// No description provided for @contactPermission.
  ///
  /// In en, this message translates to:
  /// **'Allow Talk2U notifications in Android settings to receive invitations.'**
  String get contactPermission;

  /// No description provided for @contactBackground.
  ///
  /// In en, this message translates to:
  /// **'Messages can arrive after you close Talk2U. Android may delay delivery.'**
  String get contactBackground;

  /// No description provided for @contactNext.
  ///
  /// In en, this message translates to:
  /// **'Next scheduled contact: {time}'**
  String contactNext(String time);

  /// No description provided for @contactOpenNotifications.
  ///
  /// In en, this message translates to:
  /// **'Open notification settings'**
  String get contactOpenNotifications;

  /// No description provided for @contactExactAlarms.
  ///
  /// In en, this message translates to:
  /// **'Allow more timely delivery'**
  String get contactExactAlarms;

  /// No description provided for @morningContactNote.
  ///
  /// In en, this message translates to:
  /// **'Leaving you a little good morning. Take your time waking up.'**
  String get morningContactNote;

  /// No description provided for @morningContactWarm.
  ///
  /// In en, this message translates to:
  /// **'If you\'re up, good morning. I was thinking of you.'**
  String get morningContactWarm;

  /// No description provided for @eveningContactNote.
  ///
  /// In en, this message translates to:
  /// **'Just came by to say goodnight. The rest can wait till tomorrow.'**
  String get eveningContactNote;

  /// No description provided for @eveningContactWarm.
  ///
  /// In en, this message translates to:
  /// **'Dropping by to say goodnight. I\'m around if you feel like talking.'**
  String get eveningContactWarm;

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Talk2U'**
  String get appTitle;

  /// No description provided for @companionArrival.
  ///
  /// In en, this message translates to:
  /// **'Hey, there you are.'**
  String get companionArrival;

  /// No description provided for @companionRest.
  ///
  /// In en, this message translates to:
  /// **'You sounded worn out earlier. I can keep you company for a bit. No need to find something to say.'**
  String get companionRest;

  /// No description provided for @companionRestQuiet.
  ///
  /// In en, this message translates to:
  /// **'I remember you saying you were worn out. We can take it slowly today.'**
  String get companionRestQuiet;

  /// No description provided for @companionCelebrateQuiet.
  ///
  /// In en, this message translates to:
  /// **'I thought about your good news again. Just wanted to tell you I’m happy for you.'**
  String get companionCelebrateQuiet;

  /// No description provided for @companionCelebrate.
  ///
  /// In en, this message translates to:
  /// **'I keep coming back to that ‘I did it’ feeling. I’m glad you told me.'**
  String get companionCelebrate;

  /// No description provided for @companionAskMusic.
  ///
  /// In en, this message translates to:
  /// **'I get songs stuck in my head for days. Which one has been following you around lately?'**
  String get companionAskMusic;

  /// No description provided for @companionAskQuiet.
  ///
  /// In en, this message translates to:
  /// **'I’m glad you’re here. What little thing would you like to tell me about today?'**
  String get companionAskQuiet;

  /// No description provided for @companionAskDay.
  ///
  /// In en, this message translates to:
  /// **'If today had a title, what would you call it?'**
  String get companionAskDay;

  /// No description provided for @companionAskSmile.
  ///
  /// In en, this message translates to:
  /// **'Now I’m smiling too. Want to let me in on the joke?'**
  String get companionAskSmile;

  /// No description provided for @companionAskSong.
  ///
  /// In en, this message translates to:
  /// **'What’s your favorite part of “{song}”?'**
  String companionAskSong(String song);

  /// No description provided for @companionSmile.
  ///
  /// In en, this message translates to:
  /// **'That smile is catching.'**
  String get companionSmile;

  /// No description provided for @companionCloser.
  ///
  /// In en, this message translates to:
  /// **'Oh, coming a little closer?'**
  String get companionCloser;

  /// No description provided for @companionDim.
  ///
  /// In en, this message translates to:
  /// **'It looks a little dark on camera.'**
  String get companionDim;

  /// No description provided for @companionSongTitle.
  ///
  /// In en, this message translates to:
  /// **'♪ {title}'**
  String companionSongTitle(String title);

  /// No description provided for @companionSongbook.
  ///
  /// In en, this message translates to:
  /// **'Songbook'**
  String get companionSongbook;

  /// No description provided for @companionChatOptions.
  ///
  /// In en, this message translates to:
  /// **'Chat options'**
  String get companionChatOptions;

  /// No description provided for @companionSongMissing.
  ///
  /// In en, this message translates to:
  /// **'I couldn’t find {title} in your songbook. Import the recording or look it up in a music app.'**
  String companionSongMissing(String title);

  /// No description provided for @recordingImport.
  ///
  /// In en, this message translates to:
  /// **'Import a recording'**
  String get recordingImport;

  /// No description provided for @recordingImportFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t import this recording. Choose a playable audio file up to 20 minutes and 128 MiB.'**
  String get recordingImportFailed;

  /// No description provided for @recordingSearch.
  ///
  /// In en, this message translates to:
  /// **'Song title or artist'**
  String get recordingSearch;

  /// No description provided for @recordingFindSong.
  ///
  /// In en, this message translates to:
  /// **'Play by title or artist'**
  String get recordingFindSong;

  /// No description provided for @recordingFinding.
  ///
  /// In en, this message translates to:
  /// **'Looking for your song…'**
  String get recordingFinding;

  /// No description provided for @recordingNetworkError.
  ///
  /// In en, this message translates to:
  /// **'The music catalog is unavailable. You can still play imported recordings.'**
  String get recordingNetworkError;

  /// No description provided for @recordingPreview.
  ///
  /// In en, this message translates to:
  /// **'{track} · iTunes Store preview'**
  String recordingPreview(String track);

  /// No description provided for @recordingOpenTrack.
  ///
  /// In en, this message translates to:
  /// **'Listen on Apple Music ↗'**
  String get recordingOpenTrack;

  /// No description provided for @recordingOpenOriginal.
  ///
  /// In en, this message translates to:
  /// **'Open original track ↗'**
  String get recordingOpenOriginal;

  /// No description provided for @recordingOpenedOriginal.
  ///
  /// In en, this message translates to:
  /// **'Opened the official track page for {title}.'**
  String recordingOpenedOriginal(String title);

  /// No description provided for @companionPlaybackStopped.
  ///
  /// In en, this message translates to:
  /// **'Playback stopped.'**
  String get companionPlaybackStopped;

  /// No description provided for @recordingPreviewFailed.
  ///
  /// In en, this message translates to:
  /// **'I found the track, but couldn’t play a full recording this time.'**
  String get recordingPreviewFailed;

  /// No description provided for @recordingOpenMusic.
  ///
  /// In en, this message translates to:
  /// **'Find in music app'**
  String get recordingOpenMusic;

  /// No description provided for @recordingSearchFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t open a music app or browser.'**
  String get recordingSearchFailed;

  /// No description provided for @recordingMelodies.
  ///
  /// In en, this message translates to:
  /// **'Hummed melodies'**
  String get recordingMelodies;

  /// No description provided for @recordingChoose.
  ///
  /// In en, this message translates to:
  /// **'Open Chat options → Songbook to import a recording or search for a song or artist.'**
  String get recordingChoose;

  /// No description provided for @recordingChoices.
  ///
  /// In en, this message translates to:
  /// **'Your songbook includes {tracks}.'**
  String recordingChoices(String tracks);

  /// No description provided for @companionSongChoices.
  ///
  /// In en, this message translates to:
  /// **'I can hum {titles} and more. My full list is in Chat options → Songbook.'**
  String companionSongChoices(String titles);

  /// No description provided for @companionSongAdd.
  ///
  /// In en, this message translates to:
  /// **'Add a melody'**
  String get companionSongAdd;

  /// No description provided for @companionSongSave.
  ///
  /// In en, this message translates to:
  /// **'Save melody'**
  String get companionSongSave;

  /// No description provided for @companionSongRemove.
  ///
  /// In en, this message translates to:
  /// **'Delete {title}?'**
  String companionSongRemove(String title);

  /// No description provided for @companionSongName.
  ///
  /// In en, this message translates to:
  /// **'Song title'**
  String get companionSongName;

  /// No description provided for @companionSongNotes.
  ///
  /// In en, this message translates to:
  /// **'Numbered notation'**
  String get companionSongNotes;

  /// No description provided for @companionSongHelp.
  ///
  /// In en, this message translates to:
  /// **'Separate notes with spaces. Use 1–7 for pitches, 0 for a rest and - to hold a beat. Add / for a half beat, . for a dotted note, \' or , for the octave. Example: 1 2 3 1 | 1 2 3 1. Up to 90 seconds.'**
  String get companionSongHelp;

  /// No description provided for @companionSongInvalid.
  ///
  /// In en, this message translates to:
  /// **'Check the notes and title. Choose a new title and a melody of up to 90 seconds.'**
  String get companionSongInvalid;

  /// No description provided for @companionSongFull.
  ///
  /// In en, this message translates to:
  /// **'The songbook holds up to 64 custom melodies.'**
  String get companionSongFull;

  /// No description provided for @companionSongStorageError.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t access the saved songbook.'**
  String get companionSongStorageError;

  /// No description provided for @companionDanceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Enable motion and select a character with a dance.'**
  String get companionDanceUnavailable;

  /// No description provided for @touchListening.
  ///
  /// In en, this message translates to:
  /// **'Mm, I’m listening.'**
  String get touchListening;

  /// No description provided for @touchHair.
  ///
  /// In en, this message translates to:
  /// **'You’re ruffling my hair.'**
  String get touchHair;

  /// No description provided for @touchHere.
  ///
  /// In en, this message translates to:
  /// **'Right here.'**
  String get touchHere;

  /// No description provided for @touchHello.
  ///
  /// In en, this message translates to:
  /// **'Hey, what’s up?'**
  String get touchHello;

  /// No description provided for @touchGentle.
  ///
  /// In en, this message translates to:
  /// **'Wait… please don’t touch me there.'**
  String get touchGentle;

  /// No description provided for @touchGentleRepeat.
  ///
  /// In en, this message translates to:
  /// **'Please keep your hands to yourself.'**
  String get touchGentleRepeat;

  /// No description provided for @touchBlunt.
  ///
  /// In en, this message translates to:
  /// **'Hentai! Hands off.'**
  String get touchBlunt;

  /// No description provided for @touchBluntRepeat.
  ///
  /// In en, this message translates to:
  /// **'Hands to yourself!'**
  String get touchBluntRepeat;

  /// No description provided for @touchStepBackGentle.
  ///
  /// In en, this message translates to:
  /// **'Please give me a little space.'**
  String get touchStepBackGentle;

  /// No description provided for @touchStepBackBlunt.
  ///
  /// In en, this message translates to:
  /// **'Hentai! Back off!'**
  String get touchStepBackBlunt;

  /// No description provided for @cameraObservationStart.
  ///
  /// In en, this message translates to:
  /// **'Start observation session'**
  String get cameraObservationStart;

  /// No description provided for @userGenderPreference.
  ///
  /// In en, this message translates to:
  /// **'Your gender'**
  String get userGenderPreference;

  /// No description provided for @ferHint.
  ///
  /// In en, this message translates to:
  /// **'Download FER+ in Settings to enable gaze following and expression responses (35 MB).'**
  String get ferHint;

  /// No description provided for @ferReady.
  ///
  /// In en, this message translates to:
  /// **'Installed · local facial expression recognition'**
  String get ferReady;

  /// No description provided for @ferDownload.
  ///
  /// In en, this message translates to:
  /// **'Download FER+'**
  String get ferDownload;

  /// No description provided for @ferDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Download or verification failed. Tap to retry.'**
  String get ferDownloadFailed;

  /// No description provided for @ferConcern.
  ///
  /// In en, this message translates to:
  /// **'Want to talk, or would you like some quiet company?'**
  String get ferConcern;

  /// No description provided for @ferUnavailable.
  ///
  /// In en, this message translates to:
  /// **'FER+ could not start. Check the model and device runtime.'**
  String get ferUnavailable;

  /// No description provided for @cameraObservationStop.
  ///
  /// In en, this message translates to:
  /// **'Stop observation session'**
  String get cameraObservationStop;

  /// No description provided for @cameraObservationDescription.
  ///
  /// In en, this message translates to:
  /// **'The front camera provides face and lighting cues. Observe and listen also opens the microphone for this session. Camera and microphone data are processed on this device. Session dialogue stays out of chat history. Leaving the chat or putting the app in the background closes both sensors.'**
  String get cameraObservationDescription;

  /// No description provided for @cameraObservationEnable.
  ///
  /// In en, this message translates to:
  /// **'Observe only'**
  String get cameraObservationEnable;

  /// No description provided for @observationWithListening.
  ///
  /// In en, this message translates to:
  /// **'Observe and listen'**
  String get observationWithListening;

  /// No description provided for @observationMute.
  ///
  /// In en, this message translates to:
  /// **'Turn off microphone and keep observing'**
  String get observationMute;

  /// No description provided for @observationListeningStatus.
  ///
  /// In en, this message translates to:
  /// **'Observing and listening · Microphone enabled'**
  String get observationListeningStatus;

  /// No description provided for @observationReplyTimeout.
  ///
  /// In en, this message translates to:
  /// **'The on-device reply took too long.'**
  String get observationReplyTimeout;

  /// No description provided for @observationCaptionStatus.
  ///
  /// In en, this message translates to:
  /// **'Observing and listening · Microphone enabled, replies in captions'**
  String get observationCaptionStatus;

  /// No description provided for @cameraObservationStarting.
  ///
  /// In en, this message translates to:
  /// **'Starting camera'**
  String get cameraObservationStarting;

  /// No description provided for @cameraObservationSearching.
  ///
  /// In en, this message translates to:
  /// **'Camera on · looking for a face'**
  String get cameraObservationSearching;

  /// No description provided for @cameraObservationDetected.
  ///
  /// In en, this message translates to:
  /// **'Face detected · following gaze'**
  String get cameraObservationDetected;

  /// No description provided for @cameraObservationDenied.
  ///
  /// In en, this message translates to:
  /// **'Camera permission was not granted. Allow it in system settings and try again.'**
  String get cameraObservationDenied;

  /// No description provided for @cameraObservationUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Front-camera observation is unavailable on this device.'**
  String get cameraObservationUnsupported;

  /// No description provided for @cameraObservationFailed.
  ///
  /// In en, this message translates to:
  /// **'The camera is unavailable. Close other apps using it and try again.'**
  String get cameraObservationFailed;

  /// No description provided for @cameraObservationRestart.
  ///
  /// In en, this message translates to:
  /// **'The camera is off. Tap to start it again.'**
  String get cameraObservationRestart;

  /// No description provided for @cameraObservationClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get cameraObservationClose;

  /// No description provided for @pauseDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not pause the download: {error}'**
  String pauseDownloadFailed(String error);

  /// No description provided for @qwenCapabilitiesFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not check the Qwen3 QAIRT/NPU model state. Try again.'**
  String get qwenCapabilitiesFailed;

  /// No description provided for @qwenImportFailed.
  ///
  /// In en, this message translates to:
  /// **'The on-device model import failed. The previously installed model is unchanged.'**
  String get qwenImportFailed;

  /// No description provided for @qwenImportCancelled.
  ///
  /// In en, this message translates to:
  /// **'The on-device model import was cancelled. The previously installed model is unchanged.'**
  String get qwenImportCancelled;

  /// No description provided for @qwenLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'The Qwen3 QAIRT/NPU model failed to load. Try again.'**
  String get qwenLoadFailed;

  /// No description provided for @qwenGenerateFailed.
  ///
  /// In en, this message translates to:
  /// **'On-device Qwen3 generation failed. Try again.'**
  String get qwenGenerateFailed;

  /// No description provided for @unknownError.
  ///
  /// In en, this message translates to:
  /// **'The operation failed. Try again.'**
  String get unknownError;

  /// No description provided for @mossErrorRuntime.
  ///
  /// In en, this message translates to:
  /// **'The Qualcomm QNN HTP runtime required by MOSS is unavailable.'**
  String get mossErrorRuntime;

  /// No description provided for @mossErrorInit.
  ///
  /// In en, this message translates to:
  /// **'MOSS QNN initialization failed. Try again or re-import the deployment package.'**
  String get mossErrorInit;

  /// No description provided for @mossErrorModelMissing.
  ///
  /// In en, this message translates to:
  /// **'The MOSS QNN HTP v81 deployment package is not installed.'**
  String get mossErrorModelMissing;

  /// No description provided for @mossErrorSynthesis.
  ///
  /// In en, this message translates to:
  /// **'MOSS speech synthesis failed. Try again.'**
  String get mossErrorSynthesis;

  /// No description provided for @mossErrorImport.
  ///
  /// In en, this message translates to:
  /// **'The MOSS deployment package could not be imported. Check the files and hashes.'**
  String get mossErrorImport;

  /// No description provided for @mossErrorImportBusy.
  ///
  /// In en, this message translates to:
  /// **'Another MOSS import is already running. Wait for it to finish.'**
  String get mossErrorImportBusy;

  /// No description provided for @mossCancelled.
  ///
  /// In en, this message translates to:
  /// **'The MOSS operation was cancelled.'**
  String get mossCancelled;

  /// No description provided for @mossErrorDelete.
  ///
  /// In en, this message translates to:
  /// **'The MOSS deployment package could not be deleted. Try again.'**
  String get mossErrorDelete;

  /// No description provided for @senseVoiceErrorCheck.
  ///
  /// In en, this message translates to:
  /// **'Could not check the SenseVoice model. Try again.'**
  String get senseVoiceErrorCheck;

  /// No description provided for @senseVoiceErrorRecognition.
  ///
  /// In en, this message translates to:
  /// **'SenseVoice recognition failed. Try again or reinstall the model.'**
  String get senseVoiceErrorRecognition;

  /// No description provided for @senseVoiceErrorDownload.
  ///
  /// In en, this message translates to:
  /// **'The SenseVoice download was interrupted. Try again; partial data is kept.'**
  String get senseVoiceErrorDownload;

  /// No description provided for @senseVoiceErrorRecording.
  ///
  /// In en, this message translates to:
  /// **'Microphone recording failed. Check the permission and whether another app is using it.'**
  String get senseVoiceErrorRecording;

  /// No description provided for @senseVoiceErrorImport.
  ///
  /// In en, this message translates to:
  /// **'The SenseVoice model could not be imported. Check the ZIP file.'**
  String get senseVoiceErrorImport;

  /// No description provided for @senseVoiceCancelled.
  ///
  /// In en, this message translates to:
  /// **'The SenseVoice operation was cancelled.'**
  String get senseVoiceCancelled;

  /// No description provided for @live2dDesktopHostMissing.
  ///
  /// In en, this message translates to:
  /// **'The desktop Live2D host is not installed: assets/live2d/index.html and a licensed Cubism Core for Web are missing. Add them as described in the README and rebuild; Android is unaffected.'**
  String get live2dDesktopHostMissing;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @appearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearance;

  /// No description provided for @themeMode.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get themeMode;

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get themeSystem;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @colorScheme.
  ///
  /// In en, this message translates to:
  /// **'Color scheme'**
  String get colorScheme;

  /// No description provided for @colorTeal.
  ///
  /// In en, this message translates to:
  /// **'Teal'**
  String get colorTeal;

  /// No description provided for @colorBlue.
  ///
  /// In en, this message translates to:
  /// **'Blue'**
  String get colorBlue;

  /// No description provided for @colorGreen.
  ///
  /// In en, this message translates to:
  /// **'Green'**
  String get colorGreen;

  /// No description provided for @colorRose.
  ///
  /// In en, this message translates to:
  /// **'Rose'**
  String get colorRose;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @languageSystem.
  ///
  /// In en, this message translates to:
  /// **'System language'**
  String get languageSystem;

  /// No description provided for @languageChinese.
  ///
  /// In en, this message translates to:
  /// **'Chinese'**
  String get languageChinese;

  /// No description provided for @languageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// No description provided for @modelAndApi.
  ///
  /// In en, this message translates to:
  /// **'Models and APIs'**
  String get modelAndApi;

  /// No description provided for @deviceAi.
  ///
  /// In en, this message translates to:
  /// **'On-device AI'**
  String get deviceAi;

  /// No description provided for @offlineRecognition.
  ///
  /// In en, this message translates to:
  /// **'On-device speech recognition'**
  String get offlineRecognition;

  /// No description provided for @mossSpeech.
  ///
  /// In en, this message translates to:
  /// **'MOSS on-device speech'**
  String get mossSpeech;

  /// No description provided for @mossPackageMissing.
  ///
  /// In en, this message translates to:
  /// **'Not installed · the package is about {size} from your model source'**
  String mossPackageMissing(String size);

  /// No description provided for @mossRuntimeReady.
  ///
  /// In en, this message translates to:
  /// **'MOSS QNN HTP initialized'**
  String get mossRuntimeReady;

  /// No description provided for @mossChooseDirectory.
  ///
  /// In en, this message translates to:
  /// **'Choose the directory containing moss-qnn-deployment.json'**
  String get mossChooseDirectory;

  /// No description provided for @mossChooseZip.
  ///
  /// In en, this message translates to:
  /// **'Choose the moss-qnn-v81-streaming.zip file'**
  String get mossChooseZip;

  /// No description provided for @mossImporting.
  ///
  /// In en, this message translates to:
  /// **'Importing the model'**
  String get mossImporting;

  /// No description provided for @mossImportedInitialized.
  ///
  /// In en, this message translates to:
  /// **'MOSS QNN HTP model imported and initialized'**
  String get mossImportedInitialized;

  /// No description provided for @startupPreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing local conversation...'**
  String get startupPreparing;

  /// No description provided for @startupFailed.
  ///
  /// In en, this message translates to:
  /// **'Startup failed: {error}'**
  String startupFailed(String error);

  /// No description provided for @rustCoreTimeout.
  ///
  /// In en, this message translates to:
  /// **'Rust core initialization timed out'**
  String get rustCoreTimeout;

  /// No description provided for @localDataTimeout.
  ///
  /// In en, this message translates to:
  /// **'Local data initialization timed out'**
  String get localDataTimeout;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @live2dDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'Live2D performance'**
  String get live2dDiagnostics;

  /// No description provided for @live2dDiagnosticsAutoRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refreshes every second; no need to reopen'**
  String get live2dDiagnosticsAutoRefresh;

  /// No description provided for @renderBackend.
  ///
  /// In en, this message translates to:
  /// **'Actual backend'**
  String get renderBackend;

  /// No description provided for @gpuDevice.
  ///
  /// In en, this message translates to:
  /// **'GPU device'**
  String get gpuDevice;

  /// No description provided for @renderedFrames.
  ///
  /// In en, this message translates to:
  /// **'Rendered frames'**
  String get renderedFrames;

  /// No description provided for @cpuUsage.
  ///
  /// In en, this message translates to:
  /// **'CPU usage'**
  String get cpuUsage;

  /// No description provided for @gpuUsage.
  ///
  /// In en, this message translates to:
  /// **'GPU usage'**
  String get gpuUsage;

  /// No description provided for @npuUsage.
  ///
  /// In en, this message translates to:
  /// **'NPU usage'**
  String get npuUsage;

  /// No description provided for @processScope.
  ///
  /// In en, this message translates to:
  /// **'app process'**
  String get processScope;

  /// No description provided for @deviceScope.
  ///
  /// In en, this message translates to:
  /// **'device'**
  String get deviceScope;

  /// No description provided for @usageUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get usageUnavailable;

  /// No description provided for @gpuUsageUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable: the GPU utilization node is not readable by this app'**
  String get gpuUsageUnavailable;

  /// No description provided for @npuUsageUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable: Android/QNN does not expose global NPU utilization'**
  String get npuUsageUnavailable;

  /// No description provided for @npuRecentWorkload.
  ///
  /// In en, this message translates to:
  /// **'{value}% app HTP call duty over the last second'**
  String npuRecentWorkload(String value);

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @diagnosticsFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to read Live2D performance: {error}'**
  String diagnosticsFailed(String error);

  /// No description provided for @percentValue.
  ///
  /// In en, this message translates to:
  /// **'{value}%'**
  String percentValue(String value);

  /// No description provided for @live2dDiagnosticsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Live2D performance'**
  String get live2dDiagnosticsTooltip;

  /// No description provided for @reloadLive2d.
  ///
  /// In en, this message translates to:
  /// **'Reload Live2D'**
  String get reloadLive2d;

  /// No description provided for @currentPlatformUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Live2D is unavailable on this platform'**
  String get currentPlatformUnavailable;

  /// No description provided for @mossRuntimeUnavailable.
  ///
  /// In en, this message translates to:
  /// **'QNN HTP unavailable'**
  String get mossRuntimeUnavailable;

  /// No description provided for @senseVoiceQnnUnsupported.
  ///
  /// In en, this message translates to:
  /// **'QNN HTP · ASR / LID / SER / AED'**
  String get senseVoiceQnnUnsupported;

  /// No description provided for @platform.
  ///
  /// In en, this message translates to:
  /// **'Provider'**
  String get platform;

  /// No description provided for @showSecret.
  ///
  /// In en, this message translates to:
  /// **'Show API key'**
  String get showSecret;

  /// No description provided for @hideSecret.
  ///
  /// In en, this message translates to:
  /// **'Hide API key'**
  String get hideSecret;

  /// No description provided for @apiKeyRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter an API key'**
  String get apiKeyRequired;

  /// No description provided for @apiUrl.
  ///
  /// In en, this message translates to:
  /// **'API URL'**
  String get apiUrl;

  /// No description provided for @validHttpUrlRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a complete HTTP(S) URL'**
  String get validHttpUrlRequired;

  /// No description provided for @chatModelId.
  ///
  /// In en, this message translates to:
  /// **'Chat model ID'**
  String get chatModelId;

  /// No description provided for @modelIdRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a model ID'**
  String get modelIdRequired;

  /// No description provided for @reasoningModelId.
  ///
  /// In en, this message translates to:
  /// **'Reasoning model ID (optional)'**
  String get reasoningModelId;

  /// No description provided for @maxOutputTokens.
  ///
  /// In en, this message translates to:
  /// **'Maximum output tokens'**
  String get maxOutputTokens;

  /// No description provided for @tokenRangeError.
  ///
  /// In en, this message translates to:
  /// **'Enter an integer from 1 to 131072'**
  String get tokenRangeError;

  /// No description provided for @enableReasoningByDefault.
  ///
  /// In en, this message translates to:
  /// **'Enable reasoning by default'**
  String get enableReasoningByDefault;

  /// No description provided for @reasoningRequiresModel.
  ///
  /// In en, this message translates to:
  /// **'Only applies when a reasoning model is configured for this provider'**
  String get reasoningRequiresModel;

  /// No description provided for @saveConfiguration.
  ///
  /// In en, this message translates to:
  /// **'Save configuration'**
  String get saveConfiguration;

  /// No description provided for @testConnection.
  ///
  /// In en, this message translates to:
  /// **'Test connection'**
  String get testConnection;

  /// No description provided for @manageModel.
  ///
  /// In en, this message translates to:
  /// **'Manage on-device model'**
  String get manageModel;

  /// No description provided for @deleteModel.
  ///
  /// In en, this message translates to:
  /// **'Delete model'**
  String get deleteModel;

  /// No description provided for @installQwen.
  ///
  /// In en, this message translates to:
  /// **'Install on-device model'**
  String get installQwen;

  /// No description provided for @qwenPresetHub.
  ///
  /// In en, this message translates to:
  /// **'Qualcomm AI Hub bundle available'**
  String get qwenPresetHub;

  /// No description provided for @qwenPresetImportOnly.
  ///
  /// In en, this message translates to:
  /// **'No published bundle; import QAIRT or Q4_0/Q8_0 GGUF'**
  String get qwenPresetImportOnly;

  /// No description provided for @qwenPresetInstalled.
  ///
  /// In en, this message translates to:
  /// **'Installed'**
  String get qwenPresetInstalled;

  /// No description provided for @cancelDownload.
  ///
  /// In en, this message translates to:
  /// **'Cancel import'**
  String get cancelDownload;

  /// No description provided for @importQwenBundle.
  ///
  /// In en, this message translates to:
  /// **'Import QAIRT bundle (NPU)'**
  String get importQwenBundle;

  /// No description provided for @importQwenGguf.
  ///
  /// In en, this message translates to:
  /// **'Import GGUF model'**
  String get importQwenGguf;

  /// No description provided for @qwenAccelNpu.
  ///
  /// In en, this message translates to:
  /// **'Qualcomm QNN HTP/NPU (verified)'**
  String get qwenAccelNpu;

  /// No description provided for @qwenAccelGpu.
  ///
  /// In en, this message translates to:
  /// **'Adreno GPU via llama.cpp OpenCL (verified)'**
  String get qwenAccelGpu;

  /// No description provided for @qwenAccelCpu.
  ///
  /// In en, this message translates to:
  /// **'CPU — no accelerator for this artifact'**
  String get qwenAccelCpu;

  /// No description provided for @qwenAccelPending.
  ///
  /// In en, this message translates to:
  /// **'Accelerator loaded; verified after the first completed reply'**
  String get qwenAccelPending;

  /// No description provided for @qwenAccelNotLoaded.
  ///
  /// In en, this message translates to:
  /// **'Model installed; the accelerator is not loaded yet'**
  String get qwenAccelNotLoaded;

  /// No description provided for @qwenImportedNotDetected.
  ///
  /// In en, this message translates to:
  /// **'The model was copied but the runtime does not detect it'**
  String get qwenImportedNotDetected;

  /// No description provided for @qwenImportCancelledDetail.
  ///
  /// In en, this message translates to:
  /// **'Import cancelled. The previously installed model is unchanged.'**
  String get qwenImportCancelledDetail;

  /// No description provided for @qwenImportFailedDetail.
  ///
  /// In en, this message translates to:
  /// **'{raw}\nNothing was replaced.'**
  String qwenImportFailedDetail(String raw);

  /// No description provided for @qwenGgufQuantizationUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This importer supports Q4_0 and Q8_0. Choose a GGUF in either format. The selected file uses {quantization}.'**
  String qwenGgufQuantizationUnsupported(String quantization);

  /// No description provided for @qwenInstallFirst.
  ///
  /// In en, this message translates to:
  /// **'Import the {model} model first'**
  String qwenInstallFirst(String model);

  /// No description provided for @deleteSenseVoice.
  ///
  /// In en, this message translates to:
  /// **'Delete SenseVoice'**
  String get deleteSenseVoice;

  /// No description provided for @downloadSenseVoice.
  ///
  /// In en, this message translates to:
  /// **'Download SenseVoice'**
  String get downloadSenseVoice;

  /// No description provided for @deleteMoss.
  ///
  /// In en, this message translates to:
  /// **'Delete MOSS-TTS-Nano'**
  String get deleteMoss;

  /// No description provided for @importMoss.
  ///
  /// In en, this message translates to:
  /// **'Import MOSS QNN HTP deployment'**
  String get importMoss;

  /// No description provided for @importMossZip.
  ///
  /// In en, this message translates to:
  /// **'Import from ZIP file'**
  String get importMossZip;

  /// No description provided for @importMossDir.
  ///
  /// In en, this message translates to:
  /// **'Import from extracted directory'**
  String get importMossDir;

  /// No description provided for @importSherpaZip.
  ///
  /// In en, this message translates to:
  /// **'Import from local ZIP file'**
  String get importSherpaZip;

  /// No description provided for @downloadFromInternet.
  ///
  /// In en, this message translates to:
  /// **'Download from internet'**
  String get downloadFromInternet;

  /// No description provided for @mossVoice.
  ///
  /// In en, this message translates to:
  /// **'MOSS built-in cloned voice'**
  String get mossVoice;

  /// No description provided for @stopPreview.
  ///
  /// In en, this message translates to:
  /// **'Stop preview'**
  String get stopPreview;

  /// No description provided for @previewVoice.
  ///
  /// In en, this message translates to:
  /// **'Preview selected voice'**
  String get previewVoice;

  /// No description provided for @mossPreviewText.
  ///
  /// In en, this message translates to:
  /// **'Hello, it is good to meet you. What would you like to talk about today? I will listen carefully and respond naturally.'**
  String get mossPreviewText;

  /// No description provided for @qwenReady.
  ///
  /// In en, this message translates to:
  /// **'Ready · {acceleration}'**
  String qwenReady(String acceleration);

  /// No description provided for @qwenInstallHint.
  ///
  /// In en, this message translates to:
  /// **'Import a QAIRT bundle or a GGUF. GGUF automatically tries the Hexagon NPU, OpenCL GPU and CPU in order.'**
  String get qwenInstallHint;

  /// No description provided for @qwenModelReady.
  ///
  /// In en, this message translates to:
  /// **'Ready · {license} · {size}'**
  String qwenModelReady(String license, String size);

  /// No description provided for @qwenModelPackage.
  ///
  /// In en, this message translates to:
  /// **'{license} · abliterated Qwen3-4B · QAIRT (NPU) or GGUF (NPU/GPU/CPU)'**
  String qwenModelPackage(String license);

  /// No description provided for @loadingModel.
  ///
  /// In en, this message translates to:
  /// **'Loading model...'**
  String get loadingModel;

  /// No description provided for @senseVoiceReady.
  ///
  /// In en, this message translates to:
  /// **'Ready · SM8850 QNN HTP · fully offline'**
  String get senseVoiceReady;

  /// No description provided for @senseVoiceSize.
  ///
  /// In en, this message translates to:
  /// **'About 154.5 MiB · SenseVoice INT8 · SM8850 QNN'**
  String get senseVoiceSize;

  /// No description provided for @mossGenerating.
  ///
  /// In en, this message translates to:
  /// **'Running on-device speech inference'**
  String get mossGenerating;

  /// No description provided for @mossInitializing.
  ///
  /// In en, this message translates to:
  /// **'Initializing QNN HTP contexts'**
  String get mossInitializing;

  /// No description provided for @mossReady.
  ///
  /// In en, this message translates to:
  /// **'Ready · {acceleration} · 48 kHz · Chinese/English/Japanese'**
  String mossReady(String acceleration);

  /// No description provided for @loadSettingsFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to load settings: {error}'**
  String loadSettingsFailed(String error);

  /// No description provided for @settingsWriteFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to write the settings file'**
  String get settingsWriteFailed;

  /// No description provided for @providerSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved {provider}'**
  String providerSaved(String provider);

  /// No description provided for @saveFailed.
  ///
  /// In en, this message translates to:
  /// **'Save failed: {error}'**
  String saveFailed(String error);

  /// No description provided for @connectionTestFailed.
  ///
  /// In en, this message translates to:
  /// **'Connection test failed: {error}'**
  String connectionTestFailed(String error);

  /// No description provided for @qwenInstalled.
  ///
  /// In en, this message translates to:
  /// **'Qwen3-4B-Instruct-2507 model installed and verified'**
  String get qwenInstalled;

  /// No description provided for @qwenInstallFailed.
  ///
  /// In en, this message translates to:
  /// **'Qwen3 deployment installation failed: {error}'**
  String qwenInstallFailed(String error);

  /// No description provided for @offlineModelDeleted.
  ///
  /// In en, this message translates to:
  /// **'On-device AI model deleted'**
  String get offlineModelDeleted;

  /// No description provided for @offlineModelDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to delete the on-device AI model: {error}'**
  String offlineModelDeleteFailed(String error);

  /// No description provided for @senseVoiceInstalled.
  ///
  /// In en, this message translates to:
  /// **'SenseVoice offline model installed'**
  String get senseVoiceInstalled;

  /// No description provided for @senseVoiceInstallFailed.
  ///
  /// In en, this message translates to:
  /// **'SenseVoice download failed: {error}'**
  String senseVoiceInstallFailed(String error);

  /// No description provided for @mossImported.
  ///
  /// In en, this message translates to:
  /// **'MOSS QNN HTP deployment imported and verified'**
  String get mossImported;

  /// No description provided for @mossImportFailed.
  ///
  /// In en, this message translates to:
  /// **'MOSS QNN deployment import failed: {error}'**
  String mossImportFailed(String error);

  /// No description provided for @mossDeleted.
  ///
  /// In en, this message translates to:
  /// **'MOSS-TTS-Nano model deleted'**
  String get mossDeleted;

  /// No description provided for @mossDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to delete MOSS-TTS-Nano: {error}'**
  String mossDeleteFailed(String error);

  /// No description provided for @mossVoiceChanged.
  ///
  /// In en, this message translates to:
  /// **'MOSS voice changed'**
  String get mossVoiceChanged;

  /// No description provided for @mossVoiceChangeFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to change the MOSS voice: {error}'**
  String mossVoiceChangeFailed(String error);

  /// No description provided for @mossPreviewFailed.
  ///
  /// In en, this message translates to:
  /// **'MOSS-TTS-Nano preview failed: {error}'**
  String mossPreviewFailed(String error);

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

  /// No description provided for @edit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get edit;

  /// No description provided for @send.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get send;

  /// No description provided for @copy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copy;

  /// No description provided for @copied.
  ///
  /// In en, this message translates to:
  /// **'Copied to clipboard'**
  String get copied;

  /// No description provided for @regenerate.
  ///
  /// In en, this message translates to:
  /// **'Regenerate'**
  String get regenerate;

  /// No description provided for @rewrite.
  ///
  /// In en, this message translates to:
  /// **'Rewrite'**
  String get rewrite;

  /// No description provided for @rollback.
  ///
  /// In en, this message translates to:
  /// **'Roll back'**
  String get rollback;

  /// No description provided for @editAndResend.
  ///
  /// In en, this message translates to:
  /// **'Edit and resend'**
  String get editAndResend;

  /// No description provided for @deleteMessage.
  ///
  /// In en, this message translates to:
  /// **'Delete message'**
  String get deleteMessage;

  /// No description provided for @deleteMessageConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this message?'**
  String get deleteMessageConfirm;

  /// No description provided for @rollbackConversation.
  ///
  /// In en, this message translates to:
  /// **'Roll back conversation'**
  String get rollbackConversation;

  /// No description provided for @rollbackConversationConfirm.
  ///
  /// In en, this message translates to:
  /// **'This message and every later message will be deleted, along with related memory. Continue?'**
  String get rollbackConversationConfirm;

  /// No description provided for @thinking.
  ///
  /// In en, this message translates to:
  /// **'Thinking'**
  String get thinking;

  /// No description provided for @thinkingProcess.
  ///
  /// In en, this message translates to:
  /// **'Reasoning'**
  String get thinkingProcess;

  /// No description provided for @editMessageHint.
  ///
  /// In en, this message translates to:
  /// **'Edit message...'**
  String get editMessageHint;

  /// No description provided for @typing.
  ///
  /// In en, this message translates to:
  /// **'Typing...'**
  String get typing;

  /// No description provided for @emptyReply.
  ///
  /// In en, this message translates to:
  /// **'(empty reply)'**
  String get emptyReply;

  /// No description provided for @offlineVoiceInput.
  ///
  /// In en, this message translates to:
  /// **'Offline voice input'**
  String get offlineVoiceInput;

  /// No description provided for @offlineVoiceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No offline recognition engine is available'**
  String get offlineVoiceUnavailable;

  /// No description provided for @aiResponding.
  ///
  /// In en, this message translates to:
  /// **'AI is responding...'**
  String get aiResponding;

  /// No description provided for @messageHint.
  ///
  /// In en, this message translates to:
  /// **'Type a message...'**
  String get messageHint;

  /// No description provided for @stopGenerating.
  ///
  /// In en, this message translates to:
  /// **'Stop generating'**
  String get stopGenerating;

  /// No description provided for @conversations.
  ///
  /// In en, this message translates to:
  /// **'Conversations'**
  String get conversations;

  /// No description provided for @newConversation.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get newConversation;

  /// No description provided for @noConversations.
  ///
  /// In en, this message translates to:
  /// **'No conversations'**
  String get noConversations;

  /// No description provided for @startConversationHint.
  ///
  /// In en, this message translates to:
  /// **'Create one to start chatting'**
  String get startConversationHint;

  /// No description provided for @untitledConversation.
  ///
  /// In en, this message translates to:
  /// **'Untitled conversation'**
  String get untitledConversation;

  /// No description provided for @deleteConversation.
  ///
  /// In en, this message translates to:
  /// **'Delete conversation'**
  String get deleteConversation;

  /// No description provided for @deleteConversationConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this conversation? This cannot be undone.'**
  String get deleteConversationConfirm;

  /// No description provided for @justNow.
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get justNow;

  /// No description provided for @minutesAgo.
  ///
  /// In en, this message translates to:
  /// **'{count} min ago'**
  String minutesAgo(int count);

  /// No description provided for @daysAgo.
  ///
  /// In en, this message translates to:
  /// **'{count} days ago'**
  String daysAgo(int count);

  /// No description provided for @charactersTitle.
  ///
  /// In en, this message translates to:
  /// **'My characters'**
  String get charactersTitle;

  /// No description provided for @deleteCharacter.
  ///
  /// In en, this message translates to:
  /// **'Delete character'**
  String get deleteCharacter;

  /// No description provided for @deleteCharacterConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete \"{name}\"? This cannot be undone.'**
  String deleteCharacterConfirm(String name);

  /// No description provided for @charactersImported.
  ///
  /// In en, this message translates to:
  /// **'Imported {count} characters'**
  String charactersImported(int count);

  /// No description provided for @characterImportFailed.
  ///
  /// In en, this message translates to:
  /// **'Import failed. Check the file format.'**
  String get characterImportFailed;

  /// No description provided for @exportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed: {error}'**
  String exportFailed(String error);

  /// No description provided for @shareCharacter.
  ///
  /// In en, this message translates to:
  /// **'Character profile: {name}'**
  String shareCharacter(String name);

  /// No description provided for @shareAllCharacters.
  ///
  /// In en, this message translates to:
  /// **'All character profiles'**
  String get shareAllCharacters;

  /// No description provided for @importCharacters.
  ///
  /// In en, this message translates to:
  /// **'Import characters'**
  String get importCharacters;

  /// No description provided for @exportAll.
  ///
  /// In en, this message translates to:
  /// **'Export all'**
  String get exportAll;

  /// No description provided for @export.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get export;

  /// No description provided for @createCharacter.
  ///
  /// In en, this message translates to:
  /// **'Create character'**
  String get createCharacter;

  /// No description provided for @editCharacter.
  ///
  /// In en, this message translates to:
  /// **'Edit character'**
  String get editCharacter;

  /// No description provided for @regularAssistant.
  ///
  /// In en, this message translates to:
  /// **'大肥鱼'**
  String get regularAssistant;

  /// No description provided for @directChat.
  ///
  /// In en, this message translates to:
  /// **'Start chatting without creating a character'**
  String get directChat;

  /// No description provided for @noCharacterSettings.
  ///
  /// In en, this message translates to:
  /// **'Default chat companion'**
  String get noCharacterSettings;

  /// No description provided for @characterSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to save character: {error}'**
  String characterSaveFailed(String error);

  /// No description provided for @live2dModelsImported.
  ///
  /// In en, this message translates to:
  /// **'Live2D model imported; found {count} models'**
  String live2dModelsImported(int count);

  /// No description provided for @live2dModelImportFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to import Live2D model: {error}'**
  String live2dModelImportFailed(String error);

  /// No description provided for @chooseLive2dModel.
  ///
  /// In en, this message translates to:
  /// **'Choose a Live2D model'**
  String get chooseLive2dModel;

  /// No description provided for @maoLicenseTitle.
  ///
  /// In en, this message translates to:
  /// **'Use the bundled Mao sample model'**
  String get maoLicenseTitle;

  /// No description provided for @maoLicenseDescription.
  ///
  /// In en, this message translates to:
  /// **'This model is provided by Live2D Inc. You must accept the Cubism sample-model license before using it. model/Live2d/mao/ReadMe.txt contains its source and license details.'**
  String get maoLicenseDescription;

  /// No description provided for @licenseAccepted.
  ///
  /// In en, this message translates to:
  /// **'I have read and agree'**
  String get licenseAccepted;

  /// No description provided for @maoInstalled.
  ///
  /// In en, this message translates to:
  /// **'Cubism 5 Mao model installed'**
  String get maoInstalled;

  /// No description provided for @maoInstallFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to install the bundled model: {error}'**
  String maoInstallFailed(String error);

  /// No description provided for @characterName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get characterName;

  /// No description provided for @characterNameHint.
  ///
  /// In en, this message translates to:
  /// **'Enter an AI nickname'**
  String get characterNameHint;

  /// No description provided for @characterNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a character name'**
  String get characterNameRequired;

  /// No description provided for @gender.
  ///
  /// In en, this message translates to:
  /// **'Gender'**
  String get gender;

  /// No description provided for @genderMale.
  ///
  /// In en, this message translates to:
  /// **'Male'**
  String get genderMale;

  /// No description provided for @genderFemale.
  ///
  /// In en, this message translates to:
  /// **'Female'**
  String get genderFemale;

  /// No description provided for @genderOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get genderOther;

  /// No description provided for @characterSetting.
  ///
  /// In en, this message translates to:
  /// **'Character profile'**
  String get characterSetting;

  /// No description provided for @characterSettingHelp.
  ///
  /// In en, this message translates to:
  /// **'Describe the character\'s background, personality, identity, and relationship to you. This affects responses.'**
  String get characterSettingHelp;

  /// No description provided for @characterSettingHint.
  ///
  /// In en, this message translates to:
  /// **'Describe personality, identity, and background'**
  String get characterSettingHint;

  /// No description provided for @characterSettingRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a character profile'**
  String get characterSettingRequired;

  /// No description provided for @characterDescription.
  ///
  /// In en, this message translates to:
  /// **'Introduction'**
  String get characterDescription;

  /// No description provided for @characterDescriptionHelp.
  ///
  /// In en, this message translates to:
  /// **'A short introduction shown in the character list. It does not affect responses.'**
  String get characterDescriptionHelp;

  /// No description provided for @characterDescriptionHint.
  ///
  /// In en, this message translates to:
  /// **'Introduce this character'**
  String get characterDescriptionHint;

  /// No description provided for @characterGreeting.
  ///
  /// In en, this message translates to:
  /// **'Opening message'**
  String get characterGreeting;

  /// No description provided for @characterGreetingHint.
  ///
  /// In en, this message translates to:
  /// **'Enter an opening message'**
  String get characterGreetingHint;

  /// No description provided for @dialogueStyleExample.
  ///
  /// In en, this message translates to:
  /// **'Dialogue style example'**
  String get dialogueStyleExample;

  /// No description provided for @dialogueStyleHelp.
  ///
  /// In en, this message translates to:
  /// **'Provide text that demonstrates how this character speaks.'**
  String get dialogueStyleHelp;

  /// No description provided for @dialogueStyleHint.
  ///
  /// In en, this message translates to:
  /// **'Example of this character\'s speaking style'**
  String get dialogueStyleHint;

  /// No description provided for @userName.
  ///
  /// In en, this message translates to:
  /// **'User name'**
  String get userName;

  /// No description provided for @userNameHint.
  ///
  /// In en, this message translates to:
  /// **'How the AI should address you'**
  String get userNameHint;

  /// No description provided for @userPersona.
  ///
  /// In en, this message translates to:
  /// **'User persona'**
  String get userPersona;

  /// No description provided for @userPersonaHelp.
  ///
  /// In en, this message translates to:
  /// **'Describe the identity, personality, or history you play in this conversation.'**
  String get userPersonaHelp;

  /// No description provided for @userPersonaHint.
  ///
  /// In en, this message translates to:
  /// **'Describe your role in the conversation'**
  String get userPersonaHint;

  /// No description provided for @live2dModel.
  ///
  /// In en, this message translates to:
  /// **'Live2D model'**
  String get live2dModel;

  /// No description provided for @noLive2dModel.
  ///
  /// In en, this message translates to:
  /// **'No Live2D ZIP model imported'**
  String get noLive2dModel;

  /// No description provided for @importLive2dModel.
  ///
  /// In en, this message translates to:
  /// **'Import Live2D ZIP model'**
  String get importLive2dModel;

  /// No description provided for @installMaoModel.
  ///
  /// In en, this message translates to:
  /// **'Install bundled Cubism 5 Mao model'**
  String get installMaoModel;

  /// No description provided for @tags.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get tags;

  /// No description provided for @addTag.
  ///
  /// In en, this message translates to:
  /// **'Add tag'**
  String get addTag;

  /// No description provided for @tagNameHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a tag'**
  String get tagNameHint;

  /// No description provided for @confirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirm;

  /// No description provided for @offlineSttUnavailable.
  ///
  /// In en, this message translates to:
  /// **'On-device speech recognition unavailable: {error}'**
  String offlineSttUnavailable(String error);

  /// No description provided for @continuousCallRequiresSpeech.
  ///
  /// In en, this message translates to:
  /// **'Continuous conversation requires working on-device speech recognition and synthesis'**
  String get continuousCallRequiresSpeech;

  /// No description provided for @continuousCallStartFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to start continuous conversation: {error}'**
  String continuousCallStartFailed(String error);

  /// No description provided for @continuousCallStopped.
  ///
  /// In en, this message translates to:
  /// **'Continuous conversation stopped: {error}'**
  String continuousCallStopped(String error);

  /// No description provided for @noOfflineTtsVoice.
  ///
  /// In en, this message translates to:
  /// **'No usable on-device TTS voice pack was found'**
  String get noOfflineTtsVoice;

  /// No description provided for @offlineTtsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'On-device speech synthesis unavailable: {error}'**
  String offlineTtsUnavailable(String error);

  /// No description provided for @restart.
  ///
  /// In en, this message translates to:
  /// **'Restart'**
  String get restart;

  /// No description provided for @restartConversationSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Clear messages while keeping the character profile and opening message'**
  String get restartConversationSubtitle;

  /// No description provided for @conversationStyle.
  ///
  /// In en, this message translates to:
  /// **'Conversation style'**
  String get conversationStyle;

  /// No description provided for @styleFree.
  ///
  /// In en, this message translates to:
  /// **'Free'**
  String get styleFree;

  /// No description provided for @styleDialogue.
  ///
  /// In en, this message translates to:
  /// **'Dialogue only'**
  String get styleDialogue;

  /// No description provided for @styleAction.
  ///
  /// In en, this message translates to:
  /// **'Action only'**
  String get styleAction;

  /// No description provided for @styleMixed.
  ///
  /// In en, this message translates to:
  /// **'Mixed (automatic)'**
  String get styleMixed;

  /// No description provided for @providerAndModel.
  ///
  /// In en, this message translates to:
  /// **'Provider and model'**
  String get providerAndModel;

  /// No description provided for @apiProvider.
  ///
  /// In en, this message translates to:
  /// **'API provider'**
  String get apiProvider;

  /// No description provided for @providerNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'{provider} (not configured)'**
  String providerNotConfigured(String provider);

  /// No description provided for @notConfigured.
  ///
  /// In en, this message translates to:
  /// **'Not configured'**
  String get notConfigured;

  /// No description provided for @chatModel.
  ///
  /// In en, this message translates to:
  /// **'Chat model'**
  String get chatModel;

  /// No description provided for @reasoningModelHint.
  ///
  /// In en, this message translates to:
  /// **'Reasoning model; enables the reasoning pipeline automatically'**
  String get reasoningModelHint;

  /// No description provided for @restartStory.
  ///
  /// In en, this message translates to:
  /// **'Restart story'**
  String get restartStory;

  /// No description provided for @restartStoryConfirm.
  ///
  /// In en, this message translates to:
  /// **'Restart the story? All messages will be cleared, while the character profile and opening message are kept.'**
  String get restartStoryConfirm;

  /// No description provided for @stopReading.
  ///
  /// In en, this message translates to:
  /// **'Stop reading'**
  String get stopReading;

  /// No description provided for @readLastReply.
  ///
  /// In en, this message translates to:
  /// **'Read the last reply on device'**
  String get readLastReply;

  /// No description provided for @autoReadReplies.
  ///
  /// In en, this message translates to:
  /// **'Auto-read replies'**
  String get autoReadReplies;

  /// No description provided for @autoReadRepliesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Synthesise each sentence while the reply is still streaming'**
  String get autoReadRepliesSubtitle;

  /// No description provided for @noOfflineTtsPack.
  ///
  /// In en, this message translates to:
  /// **'No on-device TTS voice pack'**
  String get noOfflineTtsPack;

  /// No description provided for @characterList.
  ///
  /// In en, this message translates to:
  /// **'Characters'**
  String get characterList;

  /// No description provided for @settingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'API keys and model configuration'**
  String get settingsSubtitle;

  /// No description provided for @hideConversation.
  ///
  /// In en, this message translates to:
  /// **'Hide conversation'**
  String get hideConversation;

  /// No description provided for @showConversation.
  ///
  /// In en, this message translates to:
  /// **'Show conversation'**
  String get showConversation;

  /// No description provided for @endContinuousCall.
  ///
  /// In en, this message translates to:
  /// **'End continuous conversation'**
  String get endContinuousCall;

  /// No description provided for @startContinuousCall.
  ///
  /// In en, this message translates to:
  /// **'Start continuous conversation'**
  String get startContinuousCall;

  /// No description provided for @conversation.
  ///
  /// In en, this message translates to:
  /// **'Conversation'**
  String get conversation;

  /// No description provided for @startNewConversation.
  ///
  /// In en, this message translates to:
  /// **'Start a new conversation'**
  String get startNewConversation;

  /// No description provided for @startNewConversationHint.
  ///
  /// In en, this message translates to:
  /// **'Type a message or choose a character'**
  String get startNewConversationHint;

  /// No description provided for @chooseCharacter.
  ///
  /// In en, this message translates to:
  /// **'Choose character'**
  String get chooseCharacter;

  /// No description provided for @llmRoute.
  ///
  /// In en, this message translates to:
  /// **'LLM · {acceleration}'**
  String llmRoute(String acceleration);

  /// No description provided for @ttsRoute.
  ///
  /// In en, this message translates to:
  /// **'TTS · {acceleration}'**
  String ttsRoute(String acceleration);

  /// No description provided for @live2dScriptFailed.
  ///
  /// In en, this message translates to:
  /// **'Live2D script error: {error}'**
  String live2dScriptFailed(String error);

  /// No description provided for @live2dRuntimeFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to start the Live2D runtime: {error}'**
  String live2dRuntimeFailed(String error);

  /// No description provided for @live2dLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to load Live2D'**
  String get live2dLoadFailed;

  /// No description provided for @live2dInvalidStatus.
  ///
  /// In en, this message translates to:
  /// **'Live2D returned an invalid status'**
  String get live2dInvalidStatus;

  /// No description provided for @callFullDuplex.
  ///
  /// In en, this message translates to:
  /// **'Hands-free · hardware AEC (interrupt anytime)'**
  String get callFullDuplex;

  /// No description provided for @callHalfDuplex.
  ///
  /// In en, this message translates to:
  /// **'Hands-free · half duplex (mic paused during playback)'**
  String get callHalfDuplex;

  /// No description provided for @diagnosticsInvalidJson.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics result is not a JSON object'**
  String get diagnosticsInvalidJson;

  /// No description provided for @micPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Microphone permission was not granted'**
  String get micPermissionDenied;

  /// No description provided for @currentOnlinePlatform.
  ///
  /// In en, this message translates to:
  /// **'the current online platform'**
  String get currentOnlinePlatform;

  /// No description provided for @offlineProviderName.
  ///
  /// In en, this message translates to:
  /// **'On-device AI'**
  String get offlineProviderName;

  /// No description provided for @mossPackageIncomplete.
  ///
  /// In en, this message translates to:
  /// **'The deployment package is incomplete or damaged. Check: {files}'**
  String mossPackageIncomplete(String files);

  /// No description provided for @live2dImportFailed.
  ///
  /// In en, this message translates to:
  /// **'Live2D model import failed. Check the ZIP file.'**
  String get live2dImportFailed;

  /// No description provided for @requestRejected.
  ///
  /// In en, this message translates to:
  /// **'The on-device runtime rejected the request.'**
  String get requestRejected;

  /// No description provided for @mossImportClosed.
  ///
  /// In en, this message translates to:
  /// **'The MOSS import was cancelled because the page was closed.'**
  String get mossImportClosed;

  /// No description provided for @captureReleased.
  ///
  /// In en, this message translates to:
  /// **'Audio capture has been released'**
  String get captureReleased;

  /// No description provided for @live2dImportUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Importing Live2D ZIP files is not supported on this platform'**
  String get live2dImportUnsupported;

  /// No description provided for @live2dNativeListMissing.
  ///
  /// In en, this message translates to:
  /// **'The native layer returned no Live2D model list'**
  String get live2dNativeListMissing;

  /// No description provided for @live2dBuiltinPathMissing.
  ///
  /// In en, this message translates to:
  /// **'The native layer returned no bundled Live2D model path'**
  String get live2dBuiltinPathMissing;

  /// No description provided for @live2dZipNotFound.
  ///
  /// In en, this message translates to:
  /// **'ZIP file not found'**
  String get live2dZipNotFound;

  /// No description provided for @live2dZipTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Live2D ZIP exceeds the {limitMb} MB import limit'**
  String live2dZipTooLarge(int limitMb);

  /// No description provided for @live2dZipEmpty.
  ///
  /// In en, this message translates to:
  /// **'ZIP file is empty or malformed'**
  String get live2dZipEmpty;

  /// No description provided for @live2dZipTooManyEntries.
  ///
  /// In en, this message translates to:
  /// **'ZIP file contains too many entries'**
  String get live2dZipTooManyEntries;

  /// No description provided for @live2dUnpackedTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Unpacked model exceeds the {limitMb} MB limit'**
  String live2dUnpackedTooLarge(int limitMb);

  /// No description provided for @live2dZipUnsafeEntry.
  ///
  /// In en, this message translates to:
  /// **'ZIP contains an out-of-bounds path: {entry}'**
  String live2dZipUnsafeEntry(String entry);

  /// No description provided for @live2dZipUnsupportedLink.
  ///
  /// In en, this message translates to:
  /// **'ZIP contains an unsupported link entry: {entry}'**
  String live2dZipUnsupportedLink(String entry);

  /// No description provided for @live2dZipNoModelJson.
  ///
  /// In en, this message translates to:
  /// **'ZIP contains no .model3.json'**
  String get live2dZipNoModelJson;

  /// No description provided for @live2dZipAbsolutePath.
  ///
  /// In en, this message translates to:
  /// **'ZIP contains an absolute path: {name}'**
  String live2dZipAbsolutePath(String name);

  /// No description provided for @live2dZipUnsafePath.
  ///
  /// In en, this message translates to:
  /// **'ZIP contains an unsafe path: {name}'**
  String live2dZipUnsafePath(String name);

  /// No description provided for @live2dModelJsonNotObject.
  ///
  /// In en, this message translates to:
  /// **'model3.json is not a JSON object'**
  String get live2dModelJsonNotObject;

  /// No description provided for @live2dModelJsonVersion.
  ///
  /// In en, this message translates to:
  /// **'Only Cubism .model3.json Version 3 is supported'**
  String get live2dModelJsonVersion;

  /// No description provided for @live2dModelJsonFileReferences.
  ///
  /// In en, this message translates to:
  /// **'model3.json is missing FileReferences'**
  String get live2dModelJsonFileReferences;

  /// No description provided for @live2dModelJsonMoc.
  ///
  /// In en, this message translates to:
  /// **'model3.json has no Moc file reference'**
  String get live2dModelJsonMoc;

  /// No description provided for @live2dModelJsonNoTextures.
  ///
  /// In en, this message translates to:
  /// **'model3.json has no texture references'**
  String get live2dModelJsonNoTextures;

  /// No description provided for @live2dTextureReferenceInvalid.
  ///
  /// In en, this message translates to:
  /// **'Texture reference is malformed'**
  String get live2dTextureReferenceInvalid;

  /// No description provided for @live2dMocInvalid.
  ///
  /// In en, this message translates to:
  /// **'{file} is not a valid moc3 file'**
  String live2dMocInvalid(String file);

  /// No description provided for @live2dMocVersionUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Cubism Core does not support moc3 version {version}'**
  String live2dMocVersionUnsupported(String version);

  /// No description provided for @live2dCdi3Version.
  ///
  /// In en, this message translates to:
  /// **'cdi3.json Version must be 3'**
  String get live2dCdi3Version;

  /// No description provided for @live2dReferenceRemote.
  ///
  /// In en, this message translates to:
  /// **'Model references a non-local resource: {ref}'**
  String live2dReferenceRemote(String ref);

  /// No description provided for @live2dReferenceTraversal.
  ///
  /// In en, this message translates to:
  /// **'Model reference escapes the model directory: {ref}'**
  String live2dReferenceTraversal(String ref);

  /// No description provided for @live2dReferenceConflict.
  ///
  /// In en, this message translates to:
  /// **'Model resource is missing or has a case conflict: {ref}'**
  String live2dReferenceConflict(String ref);

  /// No description provided for @live2dReferenceInvalid.
  ///
  /// In en, this message translates to:
  /// **'Model reference path is invalid: {ref}'**
  String live2dReferenceInvalid(String ref);

  /// No description provided for @live2dReferenceMissing.
  ///
  /// In en, this message translates to:
  /// **'Model resource is missing: {ref}'**
  String live2dReferenceMissing(String ref);

  /// No description provided for @senseVoiceCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to inspect the on-device recognition models: {error}'**
  String senseVoiceCheckFailed(String error);

  /// No description provided for @senseVoiceUnsupported.
  ///
  /// In en, this message translates to:
  /// **'On-device speech recognition is not supported on this platform'**
  String get senseVoiceUnsupported;

  /// No description provided for @senseVoiceModelIncomplete.
  ///
  /// In en, this message translates to:
  /// **'SenseVoice model files are incomplete'**
  String get senseVoiceModelIncomplete;

  /// No description provided for @senseVoiceImportIncomplete.
  ///
  /// In en, this message translates to:
  /// **'SenseVoice import did not finish'**
  String get senseVoiceImportIncomplete;

  /// No description provided for @voiceDownloadRangeInvalid.
  ///
  /// In en, this message translates to:
  /// **'Voice model resume range is invalid'**
  String get voiceDownloadRangeInvalid;

  /// No description provided for @voiceDownloadHttp.
  ///
  /// In en, this message translates to:
  /// **'Voice model download returned HTTP {status}'**
  String voiceDownloadHttp(int status);

  /// No description provided for @voiceDownloadTruncated.
  ///
  /// In en, this message translates to:
  /// **'Voice model connection closed early; waiting to resume'**
  String get voiceDownloadTruncated;

  /// No description provided for @voiceDownloadChecksumFailed.
  ///
  /// In en, this message translates to:
  /// **'Voice model SHA-256 verification failed'**
  String get voiceDownloadChecksumFailed;

  /// No description provided for @voiceDownloadSourcesUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No voice model download source is reachable'**
  String get voiceDownloadSourcesUnavailable;

  /// No description provided for @voiceArchiveDirInvalid.
  ///
  /// In en, this message translates to:
  /// **'Speech model archive directory is invalid'**
  String get voiceArchiveDirInvalid;

  /// No description provided for @senseVoiceContextIncomplete.
  ///
  /// In en, this message translates to:
  /// **'SenseVoice QNN context files are incomplete'**
  String get senseVoiceContextIncomplete;

  /// No description provided for @voiceDownloadCancelled.
  ///
  /// In en, this message translates to:
  /// **'Voice model download cancelled'**
  String get voiceDownloadCancelled;

  /// No description provided for @speechStopFirst.
  ///
  /// In en, this message translates to:
  /// **'Stop speech recognition first'**
  String get speechStopFirst;

  /// No description provided for @senseVoiceNotInstalled.
  ///
  /// In en, this message translates to:
  /// **'Download the SenseVoice offline model first'**
  String get senseVoiceNotInstalled;

  /// No description provided for @senseVoiceInstallFirst.
  ///
  /// In en, this message translates to:
  /// **'Install the SenseVoice on-device recognition model first'**
  String get senseVoiceInstallFirst;

  /// No description provided for @micStopFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to stop microphone recording: {error}'**
  String micStopFailed(String error);

  /// No description provided for @senseVoiceNoResult.
  ///
  /// In en, this message translates to:
  /// **'SenseVoice QNN returned no recognition result'**
  String get senseVoiceNoResult;

  /// No description provided for @offlineGenerationStopped.
  ///
  /// In en, this message translates to:
  /// **'On-device generation stopped'**
  String get offlineGenerationStopped;

  /// No description provided for @qnnAccelVerified.
  ///
  /// In en, this message translates to:
  /// **'Qualcomm QNN HTP/NPU (verified)'**
  String get qnnAccelVerified;

  /// No description provided for @qnnAccelLoadedPending.
  ///
  /// In en, this message translates to:
  /// **'Qualcomm QNN HTP/NPU loaded, awaiting first-run verification'**
  String get qnnAccelLoadedPending;

  /// No description provided for @geniexNotLoaded.
  ///
  /// In en, this message translates to:
  /// **'GenieX QAIRT/NPU not loaded yet'**
  String get geniexNotLoaded;

  /// No description provided for @geniexNotInstalled.
  ///
  /// In en, this message translates to:
  /// **'GenieX QAIRT/NPU model is not installed'**
  String get geniexNotInstalled;

  /// No description provided for @qwenCapabilitiesCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to inspect the {model} QAIRT/NPU model: {error}'**
  String qwenCapabilitiesCheckFailed(String model, String error);

  /// No description provided for @qwenAndroidOnly.
  ///
  /// In en, this message translates to:
  /// **'{model} QAIRT/NPU models are only supported on Android'**
  String qwenAndroidOnly(String model);

  /// No description provided for @waitForCurrentReply.
  ///
  /// In en, this message translates to:
  /// **'Wait for the current on-device reply to finish'**
  String get waitForCurrentReply;

  /// No description provided for @geniexLoadResultMissing.
  ///
  /// In en, this message translates to:
  /// **'GenieX returned no model load result'**
  String get geniexLoadResultMissing;

  /// No description provided for @qwenBackendRejected.
  ///
  /// In en, this message translates to:
  /// **'Refusing an on-device execution backend that reported no accelerator'**
  String get qwenBackendRejected;

  /// No description provided for @qwenLoadFailedDetail.
  ///
  /// In en, this message translates to:
  /// **'Qwen3 on-device model load failed: {error}'**
  String qwenLoadFailedDetail(String error);

  /// No description provided for @offlineModelBusy.
  ///
  /// In en, this message translates to:
  /// **'The on-device model is still generating the previous reply'**
  String get offlineModelBusy;

  /// No description provided for @qwenEmptyResponse.
  ///
  /// In en, this message translates to:
  /// **'Qwen3 QAIRT/NPU returned no text'**
  String get qwenEmptyResponse;

  /// No description provided for @qwenGenerateFailedDetail.
  ///
  /// In en, this message translates to:
  /// **'Qwen3 QAIRT/NPU on-device generation failed: {error}'**
  String qwenGenerateFailedDetail(String error);

  /// No description provided for @mossAccelInitialized.
  ///
  /// In en, this message translates to:
  /// **'Qualcomm QNN HTP + ORT CPU · initialized'**
  String get mossAccelInitialized;

  /// No description provided for @mossAccelInitializing.
  ///
  /// In en, this message translates to:
  /// **'QNN HTP initializing'**
  String get mossAccelInitializing;

  /// No description provided for @mossAccelCandidate.
  ///
  /// In en, this message translates to:
  /// **'QNN HTP candidate · not yet verified'**
  String get mossAccelCandidate;

  /// No description provided for @mossRuntimeInitFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to initialize the MOSS QNN runtime automatically: {error}'**
  String mossRuntimeInitFailed(String error);

  /// No description provided for @mossRuntimeNotReady.
  ///
  /// In en, this message translates to:
  /// **'The native MOSS runtime is not ready'**
  String get mossRuntimeNotReady;

  /// No description provided for @mossImportAndroidOnly.
  ///
  /// In en, this message translates to:
  /// **'Importing a MOSS QNN model is only supported on Android'**
  String get mossImportAndroidOnly;

  /// No description provided for @mossZipImportAndroidOnly.
  ///
  /// In en, this message translates to:
  /// **'Importing a MOSS QNN ZIP is only supported on Android'**
  String get mossZipImportAndroidOnly;

  /// No description provided for @mossImportFirst.
  ///
  /// In en, this message translates to:
  /// **'Import a MOSS QNN HTP v81 deployment package first'**
  String get mossImportFirst;

  /// No description provided for @mossProviderMissing.
  ///
  /// In en, this message translates to:
  /// **'MOSS-TTS-Nano returned no valid execution provider'**
  String get mossProviderMissing;

  /// No description provided for @mossNoAudio.
  ///
  /// In en, this message translates to:
  /// **'MOSS-TTS-Nano produced no playable audio'**
  String get mossNoAudio;

  /// No description provided for @mossAudioInvalid.
  ///
  /// In en, this message translates to:
  /// **'The audio produced by MOSS-TTS-Nano is invalid'**
  String get mossAudioInvalid;

  /// No description provided for @mossImportBusyWait.
  ///
  /// In en, this message translates to:
  /// **'Wait for the current model import to finish'**
  String get mossImportBusyWait;

  /// No description provided for @mossWavInvalid.
  ///
  /// In en, this message translates to:
  /// **'MOSS-TTS-Nano produced an invalid WAV file'**
  String get mossWavInvalid;

  /// No description provided for @mossWavNotPcm.
  ///
  /// In en, this message translates to:
  /// **'The MOSS WAV file is not PCM'**
  String get mossWavNotPcm;

  /// No description provided for @mossWavPcmInvalid.
  ///
  /// In en, this message translates to:
  /// **'The MOSS WAV PCM parameters are invalid'**
  String get mossWavPcmInvalid;

  /// No description provided for @mossWavPcmTruncated.
  ///
  /// In en, this message translates to:
  /// **'The MOSS WAV PCM data is incomplete'**
  String get mossWavPcmTruncated;

  /// No description provided for @editResendFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to resend the edited message: {error}'**
  String editResendFailed(String error);

  /// No description provided for @responseInterrupted.
  ///
  /// In en, this message translates to:
  /// **'The AI response was interrupted. Tap retry.'**
  String get responseInterrupted;

  /// No description provided for @prepareChatFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to prepare the conversation: {error}'**
  String prepareChatFailed(String error);

  /// No description provided for @saveUserMessageFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to save the user message'**
  String get saveUserMessageFailed;

  /// No description provided for @qwenModelMissingHint.
  ///
  /// In en, this message translates to:
  /// **'Install the abliterated Qwen3-4B model (QAIRT bundle or GGUF) in Models & API first'**
  String get qwenModelMissingHint;

  /// No description provided for @apiKeyMissingHint.
  ///
  /// In en, this message translates to:
  /// **'{provider} has no API key configured, and no ready Qwen3-4B-Instruct-2507 QAIRT/NPU model was detected'**
  String apiKeyMissingHint(String provider);

  /// No description provided for @saveOfflineReplyFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to save the on-device reply'**
  String get saveOfflineReplyFailed;

  /// No description provided for @offlineGenerateFailed.
  ///
  /// In en, this message translates to:
  /// **'On-device generation failed: {error}'**
  String offlineGenerateFailed(String error);

  /// No description provided for @stopGenerationFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to stop generation: {error}'**
  String stopGenerationFailed(String error);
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
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
