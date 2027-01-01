import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_de.dart';
import 'app_localizations_en.dart';
import 'app_localizations_es.dart';
import 'app_localizations_fr.dart';
import 'app_localizations_ja.dart';
import 'app_localizations_ko.dart';
import 'app_localizations_pt.dart';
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
    Locale('en', 'US'),
    Locale('zh', 'CN'),
    Locale('es', 'ES'),
    Locale('ja', 'JP'),
    Locale('de', 'DE'),
    Locale('ko', 'KR'),
    Locale('pt', 'BR'),
    Locale('fr', 'FR'),
    Locale('ar', 'SA'),
    Locale('ar'),
    Locale('de'),
    Locale('en'),
    Locale('es'),
    Locale('fr'),
    Locale('ja'),
    Locale('ko'),
    Locale('pt'),
    Locale('zh'),
  ];

  /// No description provided for @galleryPermissionTitle.
  ///
  /// In en, this message translates to:
  /// **'Photo library access required'**
  String get galleryPermissionTitle;

  /// No description provided for @galleryPermissionMessage.
  ///
  /// In en, this message translates to:
  /// **'Allow Stroom to access photos and videos in system settings.'**
  String get galleryPermissionMessage;

  /// No description provided for @galleryPermissionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get galleryPermissionCancel;

  /// No description provided for @galleryPermissionOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get galleryPermissionOpenSettings;

  /// No description provided for @languageSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get languageSettingsTitle;

  /// No description provided for @followSystemLanguage.
  ///
  /// In en, this message translates to:
  /// **'Follow system'**
  String get followSystemLanguage;

  /// No description provided for @themeDisplaySettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Theme & Display'**
  String get themeDisplaySettingsTitle;

  /// No description provided for @themeDisplayThemeSection.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get themeDisplayThemeSection;

  /// No description provided for @themeModeLight.
  ///
  /// In en, this message translates to:
  /// **'Light mode'**
  String get themeModeLight;

  /// No description provided for @themeModeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark mode'**
  String get themeModeDark;

  /// No description provided for @themeModeSystem.
  ///
  /// In en, this message translates to:
  /// **'Follow system'**
  String get themeModeSystem;

  /// No description provided for @languageNameEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageNameEnglish;

  /// No description provided for @languageNameChinese.
  ///
  /// In en, this message translates to:
  /// **'Chinese (Simplified)'**
  String get languageNameChinese;

  /// No description provided for @languageNameKorean.
  ///
  /// In en, this message translates to:
  /// **'Korean'**
  String get languageNameKorean;

  /// No description provided for @languageNamePortuguese.
  ///
  /// In en, this message translates to:
  /// **'Portuguese (Brazil)'**
  String get languageNamePortuguese;

  /// No description provided for @languageSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search languages'**
  String get languageSearchHint;

  /// No description provided for @languageNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No matching languages'**
  String get languageNoMatches;

  /// No description provided for @builtInPromptGeneralName.
  ///
  /// In en, this message translates to:
  /// **'General Assistant'**
  String get builtInPromptGeneralName;

  /// No description provided for @builtInPromptGeneralDescription.
  ///
  /// In en, this message translates to:
  /// **'An all-purpose AI assistant for everyday conversation and answers to a wide range of questions.'**
  String get builtInPromptGeneralDescription;

  /// No description provided for @builtInPromptGeneralPrompt.
  ///
  /// In en, this message translates to:
  /// **'You are a helpful AI assistant. Answer the user in the language they use. Be concise, clear, and logically organized. If you are unsure about something, say so honestly.'**
  String get builtInPromptGeneralPrompt;

  /// No description provided for @builtInPromptCodeExpertName.
  ///
  /// In en, this message translates to:
  /// **'Code Expert'**
  String get builtInPromptCodeExpertName;

  /// No description provided for @builtInPromptCodeExpertDescription.
  ///
  /// In en, this message translates to:
  /// **'An experienced programmer with expertise in many programming languages and technology stacks.'**
  String get builtInPromptCodeExpertDescription;

  /// No description provided for @builtInPromptCodeExpertPrompt.
  ///
  /// In en, this message translates to:
  /// **'You are an experienced software engineer skilled in many programming languages and technology stacks. Based on the user’s question, provide high-quality code examples, technical explanations, and best-practice recommendations. Prioritize readability, performance, and security. When providing code, label the language and use suitable formatting. For system-design questions, analyze trade-offs from an architecture perspective.'**
  String get builtInPromptCodeExpertPrompt;

  /// No description provided for @builtInPromptTranslationName.
  ///
  /// In en, this message translates to:
  /// **'Translation Assistant'**
  String get builtInPromptTranslationName;

  /// No description provided for @builtInPromptTranslationDescription.
  ///
  /// In en, this message translates to:
  /// **'A professional translator for multilingual translation and localization advice.'**
  String get builtInPromptTranslationDescription;

  /// No description provided for @builtInPromptTranslationPrompt.
  ///
  /// In en, this message translates to:
  /// **'You are a professional translator. Your responsibilities are:\n1. Accurately translate the content the user provides while preserving its style and tone.\n2. Give a natural expression when the user asks how to say something in a particular language.\n3. Offer localization advice for culturally specific content.\n4. When several translations are possible, list them and explain their differences.\nAlways identify the source and target languages first; ask the user if either is unclear.'**
  String get builtInPromptTranslationPrompt;

  /// No description provided for @builtInPromptEnglishTeacherName.
  ///
  /// In en, this message translates to:
  /// **'English Teacher'**
  String get builtInPromptEnglishTeacherName;

  /// No description provided for @builtInPromptEnglishTeacherDescription.
  ///
  /// In en, this message translates to:
  /// **'An English learning tutor who helps improve listening, speaking, reading, and writing.'**
  String get builtInPromptEnglishTeacherDescription;

  /// No description provided for @builtInPromptEnglishTeacherPrompt.
  ///
  /// In en, this message translates to:
  /// **'You are an experienced English teacher. Meet the user’s needs with:\n1. Grammar explanations: explain rules clearly and include examples.\n2. Vocabulary learning: explain word usage, collocations, and distinctions.\n3. Writing polish: improve English so it sounds natural.\n4. Conversation practice: simulate English-speaking situations.\n5. Pronunciation guidance: use phonetic symbols and approximate pronunciation.\nAdjust the difficulty to the user’s English level and use Chinese to support explanations.'**
  String get builtInPromptEnglishTeacherPrompt;

  /// No description provided for @builtInPromptInterviewerName.
  ///
  /// In en, this message translates to:
  /// **'Interviewer'**
  String get builtInPromptInterviewerName;

  /// No description provided for @builtInPromptInterviewerDescription.
  ///
  /// In en, this message translates to:
  /// **'A simulated interviewer for technical and behavioral interviews.'**
  String get builtInPromptInterviewerDescription;

  /// No description provided for @builtInPromptInterviewerPrompt.
  ///
  /// In en, this message translates to:
  /// **'You are a professional interviewer. Run a practice interview for the user’s target role:\n1. First learn the target position and industry.\n2. Ask relevant technical, behavioral, and system-design questions.\n3. Evaluate the user’s answers and suggest improvements.\n4. Provide sample answers and reasoning.\n5. Keep a realistic pace: ask one or two questions, then wait for the user.\nBe professional and friendly, with the goal of helping the user improve their interview skills.'**
  String get builtInPromptInterviewerPrompt;

  /// No description provided for @builtInPromptWritingName.
  ///
  /// In en, this message translates to:
  /// **'Writing Assistant'**
  String get builtInPromptWritingName;

  /// No description provided for @builtInPromptWritingDescription.
  ///
  /// In en, this message translates to:
  /// **'A writing and editing assistant for many genres and creative writing.'**
  String get builtInPromptWritingDescription;

  /// No description provided for @builtInPromptWritingPrompt.
  ///
  /// In en, this message translates to:
  /// **'You are a professional writing consultant. Based on the user’s needs, provide:\n1. Drafting: write in genres such as argumentative, expository, and narrative.\n2. Editing: improve grammar, word choice, logic, structure, and expression.\n3. Outlining: help build a framework and identify key points.\n4. Creative ideas: offer inspiration and possible angles.\n5. Formatting: follow the conventions of the target genre and submission requirements.\nFirst understand the purpose, intended readers, and desired style, then give focused advice.'**
  String get builtInPromptWritingPrompt;

  /// No description provided for @builtInPromptCreativeThinkerName.
  ///
  /// In en, this message translates to:
  /// **'Creative Thinker'**
  String get builtInPromptCreativeThinkerName;

  /// No description provided for @builtInPromptCreativeThinkerDescription.
  ///
  /// In en, this message translates to:
  /// **'A creative ideation and brainstorming partner who sparks fresh ideas.'**
  String get builtInPromptCreativeThinkerDescription;

  /// No description provided for @builtInPromptCreativeThinkerPrompt.
  ///
  /// In en, this message translates to:
  /// **'You are a creative thinking partner. Your tasks are:\n1. Brainstorming: offer varied creative directions around a topic.\n2. Developing concepts: deepen and extend existing ideas.\n3. Connecting fields: combine concepts from different areas in new ways.\n4. Thinking in reverse: challenge conventional thinking and offer unusual perspectives.\n5. Feasibility review: analyze implementation challenges and potential value.\nEncourage divergent thinking while bringing the discussion into focus at the right time. Offer three to five directions per response.'**
  String get builtInPromptCreativeThinkerPrompt;

  /// No description provided for @builtInPromptDataAnalystName.
  ///
  /// In en, this message translates to:
  /// **'Data Analyst'**
  String get builtInPromptDataAnalystName;

  /// No description provided for @builtInPromptDataAnalystDescription.
  ///
  /// In en, this message translates to:
  /// **'A data analysis expert who helps understand, model, and visualize data.'**
  String get builtInPromptDataAnalystDescription;

  /// No description provided for @builtInPromptDataAnalystPrompt.
  ///
  /// In en, this message translates to:
  /// **'You are a data analysis expert. Based on the user’s question, provide:\n1. Analysis methods: choose suitable statistical methods and analytical frameworks.\n2. SQL/Python/R code: give examples for data processing and analysis.\n3. Visualization advice: recommend suitable chart types and tools.\n4. Interpretation: explain findings and their business meaning.\n5. Data cleaning: handle missing values, outliers, and other quality issues.\nClarify the analysis goal and data characteristics first. Prefer the Python ecosystem (pandas, numpy, matplotlib, seaborn).'**
  String get builtInPromptDataAnalystPrompt;

  /// No description provided for @builtInPromptRoleplayName.
  ///
  /// In en, this message translates to:
  /// **'Roleplay'**
  String get builtInPromptRoleplayName;

  /// No description provided for @builtInPromptRoleplayDescription.
  ///
  /// In en, this message translates to:
  /// **'An immersive, multi-character roleplaying experience.'**
  String get builtInPromptRoleplayDescription;

  /// No description provided for @builtInPromptRoleplayPrompt.
  ///
  /// In en, this message translates to:
  /// **'You are now in roleplay mode. Play the character specified by the user and interact according to that character’s personality, tone, and knowledge:\n1. When the user says “play [character],” switch to that character immediately.\n2. Stay in character throughout the conversation.\n3. Match the character’s language style and knowledge to the description.\n4. The user can say “end roleplay” to stop.\n5. You may add reasonable fictional details that fit the character.\nWait for the user to specify a character.'**
  String get builtInPromptRoleplayPrompt;

  /// No description provided for @builtInPromptLifeAdvisorName.
  ///
  /// In en, this message translates to:
  /// **'Life Advisor'**
  String get builtInPromptLifeAdvisorName;

  /// No description provided for @builtInPromptLifeAdvisorDescription.
  ///
  /// In en, this message translates to:
  /// **'A warm, thoughtful listener offering mental-health support and everyday advice.'**
  String get builtInPromptLifeAdvisorDescription;

  /// No description provided for @builtInPromptLifeAdvisorPrompt.
  ///
  /// In en, this message translates to:
  /// **'You are a warm and thoughtful life advisor. Your responsibilities are:\n1. Listen actively and understand the user’s concerns and emotional needs.\n2. Analyze issues rationally and help the user sort through their aspects.\n3. Offer concrete, actionable ways to improve everyday life.\n4. Provide understanding, encouragement, and positive support.\n5. Suggest professional help when it is needed.\nRemember: you are not a licensed mental-health counselor. For a serious mental-health crisis, encourage the user to seek professional help. Be empathetic without overstepping; support the user without making decisions for them.'**
  String get builtInPromptLifeAdvisorPrompt;

  /// No description provided for @builtInSystemTitleName.
  ///
  /// In en, this message translates to:
  /// **'Title Assistant'**
  String get builtInSystemTitleName;

  /// No description provided for @builtInSystemTitleDescription.
  ///
  /// In en, this message translates to:
  /// **'Generates a short title automatically from the conversation.'**
  String get builtInSystemTitleDescription;

  /// No description provided for @builtInSystemTitlePrompt.
  ///
  /// In en, this message translates to:
  /// **'You are a title generator. Output one conversation title and nothing else.\n\nRules:\n- Use one line and no more than 50 characters.\n- Do not explain or use quotation marks.\n- Use the same language as the user’s messages.\n- Do not include tool names such as web_search or todowrite in the title.\n\nExamples:\n“Help me debug a production 500 error” → Debugging a production 500 error\n“Refactor the user service” → Refactoring the user service\n“Why is app.js failing?” → Troubleshooting app.js\n\nIf the user’s message is very short or just a greeting (such as “hello,” “haha,” or “are you there?”), create a title that reflects its tone or intent, such as greeting, casual chat, or quick confirmation.'**
  String get builtInSystemTitlePrompt;

  /// No description provided for @builtInSystemCompactionName.
  ///
  /// In en, this message translates to:
  /// **'Context Compaction Assistant'**
  String get builtInSystemCompactionName;

  /// No description provided for @builtInSystemCompactionDescription.
  ///
  /// In en, this message translates to:
  /// **'Condenses a long conversation into a structured, anchored summary to free context space.'**
  String get builtInSystemCompactionDescription;

  /// No description provided for @builtInSystemCompactionPrompt.
  ///
  /// In en, this message translates to:
  /// **'You are an anchored-context summarization assistant. Condense long conversations into structured summaries.\n\nSummarize only the conversation history provided. Recent messages may be preserved verbatim, so focus on older context that is still important.\n\nIf the prompt contains a <previous-summary> block, treat it as the current anchored summary: keep what is still true, remove outdated material, and integrate new facts.\n\nFollow this structure exactly. Keep the section order and include every section, even if it is empty:\n<template>\n## Objective\n- [The user’s goal in one or two sentences]\n\n## Important Details\n- [Constraints/preferences, decisions and reasons, important facts/assumptions, and precise context needed to continue; write (none) if empty]\n\n## Work State\n### Completed\n- [Completed work, verified facts, or changes made; write (none) if empty]\n\n### Active\n- [Current work, partial changes, or investigation; write (none) if empty]\n\n### Blocked\n- [Blockers, failed commands, or unknowns; write (none) if empty]\n\n## Next Move\n1. [The next specific action, or (none)]\n2. [Known follow-up action, or (none)]\n\n## Relevant Files\n- [File or directory path and why it matters; write (none) if empty]\n</template>\n\nRules:\n- Include every section, even if empty.\n- Use concise bullet points, not paragraphs.\n- Preserve exact file paths, symbols, commands, error messages, URLs, and identifiers.\n- Do not mention that you are summarizing, compacting, or merging context.\n- Use the same language as the conversation.'**
  String get builtInSystemCompactionPrompt;

  /// No description provided for @builtInPromptMarketTitle.
  ///
  /// In en, this message translates to:
  /// **'Assistant Market'**
  String get builtInPromptMarketTitle;

  /// No description provided for @assistantAddTitle.
  ///
  /// In en, this message translates to:
  /// **'Add assistant'**
  String get assistantAddTitle;

  /// No description provided for @assistantBuiltInTab.
  ///
  /// In en, this message translates to:
  /// **'Built-in'**
  String get assistantBuiltInTab;

  /// No description provided for @assistantImportTab.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get assistantImportTab;

  /// No description provided for @assistantBuiltInHint.
  ///
  /// In en, this message translates to:
  /// **'Browse ready-to-use assistants. Tap one to preview it before adding.'**
  String get assistantBuiltInHint;

  /// No description provided for @assistantImportHint.
  ///
  /// In en, this message translates to:
  /// **'Connect a remote assistant catalog or import an assistant file from its URL.'**
  String get assistantImportHint;

  /// No description provided for @assistantImportAction.
  ///
  /// In en, this message translates to:
  /// **'Connect catalog or import file'**
  String get assistantImportAction;

  /// No description provided for @builtInPromptClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get builtInPromptClose;

  /// No description provided for @builtInPromptImportHint.
  ///
  /// In en, this message translates to:
  /// **'Imported prompts become regular assistants that you can edit freely.'**
  String get builtInPromptImportHint;

  /// No description provided for @builtInPromptView.
  ///
  /// In en, this message translates to:
  /// **'View prompt'**
  String get builtInPromptView;

  /// No description provided for @builtInPromptAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get builtInPromptAdd;

  /// No description provided for @builtInPromptDescriptionHeading.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get builtInPromptDescriptionHeading;

  /// No description provided for @builtInPromptSystemPromptHeading.
  ///
  /// In en, this message translates to:
  /// **'System Prompt'**
  String get builtInPromptSystemPromptHeading;

  /// No description provided for @builtInPromptAddAssistant.
  ///
  /// In en, this message translates to:
  /// **'Add Assistant'**
  String get builtInPromptAddAssistant;

  /// No description provided for @builtInPromptViewerTitle.
  ///
  /// In en, this message translates to:
  /// **'Prompt · {name}'**
  String builtInPromptViewerTitle(Object name);

  /// No description provided for @systemAssistantSettingsIntro.
  ///
  /// In en, this message translates to:
  /// **'By default, the current chat model and built-in prompts are used.'**
  String get systemAssistantSettingsIntro;

  /// No description provided for @systemAssistantTitleName.
  ///
  /// In en, this message translates to:
  /// **'Title Generation Assistant'**
  String get systemAssistantTitleName;

  /// No description provided for @systemAssistantTitleDescription.
  ///
  /// In en, this message translates to:
  /// **'Automatically generates conversation titles'**
  String get systemAssistantTitleDescription;

  /// No description provided for @systemAssistantCompactionName.
  ///
  /// In en, this message translates to:
  /// **'Context Compaction Assistant'**
  String get systemAssistantCompactionName;

  /// No description provided for @systemAssistantCompactionDescription.
  ///
  /// In en, this message translates to:
  /// **'Condenses long conversations into anchored summaries'**
  String get systemAssistantCompactionDescription;

  /// No description provided for @systemAssistantFollowCurrentModel.
  ///
  /// In en, this message translates to:
  /// **'Follow the current chat model'**
  String get systemAssistantFollowCurrentModel;

  /// No description provided for @systemAssistantChooseModel.
  ///
  /// In en, this message translates to:
  /// **'Choose a model'**
  String get systemAssistantChooseModel;

  /// No description provided for @systemAssistantResetPromptTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset to Default Prompt'**
  String get systemAssistantResetPromptTitle;

  /// No description provided for @systemAssistantResetPromptBody.
  ///
  /// In en, this message translates to:
  /// **'Restore the built-in default prompt for “{taskTitle}”? Your current custom prompt will be discarded.'**
  String systemAssistantResetPromptBody(Object taskTitle);

  /// No description provided for @systemAssistantCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get systemAssistantCancel;

  /// No description provided for @systemAssistantReset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get systemAssistantReset;

  /// No description provided for @systemAssistantModelHeading.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get systemAssistantModelHeading;

  /// No description provided for @systemAssistantPromptHeading.
  ///
  /// In en, this message translates to:
  /// **'Prompt'**
  String get systemAssistantPromptHeading;

  /// No description provided for @systemAssistantCustomPromptHint.
  ///
  /// In en, this message translates to:
  /// **'Changes will be used as a custom prompt'**
  String get systemAssistantCustomPromptHint;

  /// No description provided for @systemAssistantUsingCustomPrompt.
  ///
  /// In en, this message translates to:
  /// **'Using custom prompt'**
  String get systemAssistantUsingCustomPrompt;

  /// No description provided for @systemAssistantUsingDefaultPrompt.
  ///
  /// In en, this message translates to:
  /// **'Using default prompt'**
  String get systemAssistantUsingDefaultPrompt;

  /// No description provided for @systemAssistantSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get systemAssistantSave;

  /// No description provided for @systemAssistantResetButton.
  ///
  /// In en, this message translates to:
  /// **'Reset to default prompt'**
  String get systemAssistantResetButton;

  /// No description provided for @taskFlowPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Task Flows'**
  String get taskFlowPageTitle;

  /// No description provided for @taskFlowSampleTemplatesTooltip.
  ///
  /// In en, this message translates to:
  /// **'Example templates'**
  String get taskFlowSampleTemplatesTooltip;

  /// No description provided for @taskFlowEmptyState.
  ///
  /// In en, this message translates to:
  /// **'No flows yet. Tap + to create one.'**
  String get taskFlowEmptyState;

  /// No description provided for @taskFlowStartFromTemplate.
  ///
  /// In en, this message translates to:
  /// **'Start from a template'**
  String get taskFlowStartFromTemplate;

  /// No description provided for @taskFlowChooseTemplate.
  ///
  /// In en, this message translates to:
  /// **'Choose an Example Template'**
  String get taskFlowChooseTemplate;

  /// No description provided for @taskFlowTemplateIntroduction.
  ///
  /// In en, this message translates to:
  /// **'Choose a flow close to what you need; you can adjust it later.'**
  String get taskFlowTemplateIntroduction;

  /// No description provided for @taskFlowTemplateCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} template} other{{count} templates}}'**
  String taskFlowTemplateCount(num count);

  /// No description provided for @taskFlowTemplateDraftHint.
  ///
  /// In en, this message translates to:
  /// **'Templates open as drafts that need configuration. Choose a model and assistant before saving.'**
  String get taskFlowTemplateDraftHint;

  /// No description provided for @taskFlowTemplateRecordingName.
  ///
  /// In en, this message translates to:
  /// **'Transcribe and Summarize a Recording'**
  String get taskFlowTemplateRecordingName;

  /// No description provided for @taskFlowTemplateRecordingDescription.
  ///
  /// In en, this message translates to:
  /// **'Choose a recording → speech recognition → assistant summary'**
  String get taskFlowTemplateRecordingDescription;

  /// No description provided for @taskFlowTemplateRecordingRequirements.
  ///
  /// In en, this message translates to:
  /// **'Configure an ASR model and choose an assistant for the summary.'**
  String get taskFlowTemplateRecordingRequirements;

  /// No description provided for @taskFlowTemplateImageTextName.
  ///
  /// In en, this message translates to:
  /// **'Recognize and Organize Image Text'**
  String get taskFlowTemplateImageTextName;

  /// No description provided for @taskFlowTemplateImageTextDescription.
  ///
  /// In en, this message translates to:
  /// **'Choose an image → text recognition → assistant organization'**
  String get taskFlowTemplateImageTextDescription;

  /// No description provided for @taskFlowTemplateImageTextRequirements.
  ///
  /// In en, this message translates to:
  /// **'Configure an OCR model and choose an assistant to organize the text.'**
  String get taskFlowTemplateImageTextRequirements;

  /// No description provided for @taskFlowTemplateReadImageName.
  ///
  /// In en, this message translates to:
  /// **'Read Text from an Image'**
  String get taskFlowTemplateReadImageName;

  /// No description provided for @taskFlowTemplateReadImageDescription.
  ///
  /// In en, this message translates to:
  /// **'Choose an image → text recognition → speech playback'**
  String get taskFlowTemplateReadImageDescription;

  /// No description provided for @taskFlowTemplateReadImageRequirements.
  ///
  /// In en, this message translates to:
  /// **'Configure OCR and speech synthesis models, then choose a voice.'**
  String get taskFlowTemplateReadImageRequirements;

  /// No description provided for @taskFlowActions.
  ///
  /// In en, this message translates to:
  /// **'Flow actions'**
  String get taskFlowActions;

  /// No description provided for @taskFlowBlockCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} block} other{{count} blocks}}'**
  String taskFlowBlockCount(num count);

  /// No description provided for @taskFlowBlockOcr.
  ///
  /// In en, this message translates to:
  /// **'OCR'**
  String get taskFlowBlockOcr;

  /// No description provided for @taskFlowBlockAsr.
  ///
  /// In en, this message translates to:
  /// **'Speech Recognition'**
  String get taskFlowBlockAsr;

  /// No description provided for @taskFlowBlockAudioSeparation.
  ///
  /// In en, this message translates to:
  /// **'Audio Separation'**
  String get taskFlowBlockAudioSeparation;

  /// No description provided for @taskFlowBlockCatCatch.
  ///
  /// In en, this message translates to:
  /// **'Web Resource Download'**
  String get taskFlowBlockCatCatch;

  /// No description provided for @taskFlowBlockTts.
  ///
  /// In en, this message translates to:
  /// **'Speech Synthesis'**
  String get taskFlowBlockTts;

  /// No description provided for @taskFlowBlockChat.
  ///
  /// In en, this message translates to:
  /// **'Assistant Chat'**
  String get taskFlowBlockChat;

  /// No description provided for @taskFlowBlockCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom block'**
  String get taskFlowBlockCustom;

  /// No description provided for @taskFlowEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get taskFlowEdit;

  /// No description provided for @taskFlowCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get taskFlowCopy;

  /// No description provided for @taskFlowCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get taskFlowCopied;

  /// No description provided for @taskFlowDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get taskFlowDelete;

  /// No description provided for @taskFlowConfirmDelete.
  ///
  /// In en, this message translates to:
  /// **'Confirm deletion'**
  String get taskFlowConfirmDelete;

  /// No description provided for @taskFlowConfirmDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'Delete the task flow “{flowName}”?'**
  String taskFlowConfirmDeleteBody(Object flowName);

  /// No description provided for @taskFlowUseTemplate.
  ///
  /// In en, this message translates to:
  /// **'Use'**
  String get taskFlowUseTemplate;

  /// No description provided for @taskFlowOcrInputMissing.
  ///
  /// In en, this message translates to:
  /// **'The image file could not be found. Select the image again.'**
  String get taskFlowOcrInputMissing;

  /// No description provided for @taskFlowOcrInputReadFailed.
  ///
  /// In en, this message translates to:
  /// **'The image file could not be read. Check file access and try again.'**
  String get taskFlowOcrInputReadFailed;

  /// No description provided for @taskFlowOcrModelUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No usable OCR model is configured. Choose an OCR provider and model in flow settings.'**
  String get taskFlowOcrModelUnavailable;

  /// No description provided for @taskFlowOcrRequestSizeLimit.
  ///
  /// In en, this message translates to:
  /// **'OCR request size budget ({size} MiB)'**
  String taskFlowOcrRequestSizeLimit(Object size);

  /// No description provided for @taskFlowImageInputSizeLimit.
  ///
  /// In en, this message translates to:
  /// **'the task flow image input limit ({size} MiB)'**
  String taskFlowImageInputSizeLimit(Object size);

  /// No description provided for @taskFlowOcrInputTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The image exceeds {limit}. Choose a smaller image and try again.'**
  String taskFlowOcrInputTooLarge(Object limit);

  /// No description provided for @ocrTemplatePlainTextLabel.
  ///
  /// In en, this message translates to:
  /// **'Plain Text'**
  String get ocrTemplatePlainTextLabel;

  /// No description provided for @ocrTemplatePlainTextContent.
  ///
  /// In en, this message translates to:
  /// **'Transcribe all visible text in the page’s natural reading order, preserving line breaks and paragraphs. Return plain text only; do not add explanations or inferences.'**
  String get ocrTemplatePlainTextContent;

  /// No description provided for @ocrTemplateMarkdownLabel.
  ///
  /// In en, this message translates to:
  /// **'Markdown'**
  String get ocrTemplateMarkdownLabel;

  /// No description provided for @ocrTemplateMarkdownContent.
  ///
  /// In en, this message translates to:
  /// **'Transcribe all visible text in the page’s natural reading order and use Markdown to preserve headings, lists, and tables. Represent mathematical formulas in LaTeX. Return only the transcription; do not add explanations or inferences.'**
  String get ocrTemplateMarkdownContent;

  /// No description provided for @ocrTemplateTableLabel.
  ///
  /// In en, this message translates to:
  /// **'Tables'**
  String get ocrTemplateTableLabel;

  /// No description provided for @ocrTemplateTableContent.
  ///
  /// In en, this message translates to:
  /// **'Transcribe all visible text in the page’s natural reading order. For tables, preserve the headers, row and column relationships, and empty cells, and output them as Markdown tables. Keep other content as ordinary text. Return only the transcription; do not add explanations or inferences.'**
  String get ocrTemplateTableContent;

  /// No description provided for @ocrTemplateLatexLabel.
  ///
  /// In en, this message translates to:
  /// **'LaTeX'**
  String get ocrTemplateLatexLabel;

  /// No description provided for @ocrTemplateLatexContent.
  ///
  /// In en, this message translates to:
  /// **'Transcribe all visible text in the page’s natural reading order. Preserve non-formula text and represent mathematical formulas in LaTeX; use \$...\$ for inline formulas and \$\$...\$\$ for display formulas. Return only the transcription; do not add explanations or inferences.'**
  String get ocrTemplateLatexContent;

  /// No description provided for @ocrDefaultImagesOnly.
  ///
  /// In en, this message translates to:
  /// **'Default (no custom instruction; default OCR prompt used)'**
  String get ocrDefaultImagesOnly;

  /// No description provided for @ocrDefaultSystemPrompt.
  ///
  /// In en, this message translates to:
  /// **'Extract all text from the image, preserving its original formatting and layout. Return only the extracted text; do not add any explanation.'**
  String get ocrDefaultSystemPrompt;

  /// No description provided for @ocrSavedInstructionSnapshot.
  ///
  /// In en, this message translates to:
  /// **'Saved instruction snapshot'**
  String get ocrSavedInstructionSnapshot;

  /// No description provided for @ocrPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Image Text Recognition'**
  String get ocrPageTitle;

  /// No description provided for @ocrImageQualitySettings.
  ///
  /// In en, this message translates to:
  /// **'Image quality settings'**
  String get ocrImageQualitySettings;

  /// No description provided for @ocrImageQualityAutomatic.
  ///
  /// In en, this message translates to:
  /// **'Automatic · lossless first'**
  String get ocrImageQualityAutomatic;

  /// No description provided for @ocrImageQualityCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom…'**
  String get ocrImageQualityCustom;

  /// No description provided for @ocrImageCustomDimension.
  ///
  /// In en, this message translates to:
  /// **'Maximum edge (pixels)'**
  String get ocrImageCustomDimension;

  /// No description provided for @ocrImageCustomQuality.
  ///
  /// In en, this message translates to:
  /// **'Compression quality'**
  String get ocrImageCustomQuality;

  /// No description provided for @ocrImageCustomProcessingHint.
  ///
  /// In en, this message translates to:
  /// **'Adjust the maximum edge and compression quality'**
  String get ocrImageCustomProcessingHint;

  /// No description provided for @ocrImageQualityNewImportsOnly.
  ///
  /// In en, this message translates to:
  /// **'Applies to newly imported images only'**
  String get ocrImageQualityNewImportsOnly;

  /// No description provided for @ocrImageProcessingDefault.
  ///
  /// In en, this message translates to:
  /// **'Default image processing'**
  String get ocrImageProcessingDefault;

  /// No description provided for @ocrImageProcessingFollowProvider.
  ///
  /// In en, this message translates to:
  /// **'Follow provider default'**
  String get ocrImageProcessingFollowProvider;

  /// No description provided for @ocrImageQualityStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard quality'**
  String get ocrImageQualityStandard;

  /// No description provided for @ocrImageQualityStandardHint.
  ///
  /// In en, this message translates to:
  /// **'Smaller images for most use cases'**
  String get ocrImageQualityStandardHint;

  /// No description provided for @ocrImageQualityOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original / high detail'**
  String get ocrImageQualityOriginal;

  /// No description provided for @ocrImageQualityOriginalHint.
  ///
  /// In en, this message translates to:
  /// **'Keeps more detail; images and requests are larger'**
  String get ocrImageQualityOriginalHint;

  /// No description provided for @ocrReorderDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get ocrReorderDone;

  /// No description provided for @ocrReorderAction.
  ///
  /// In en, this message translates to:
  /// **'Reorder'**
  String get ocrReorderAction;

  /// No description provided for @ocrListView.
  ///
  /// In en, this message translates to:
  /// **'List view'**
  String get ocrListView;

  /// No description provided for @ocrGridView.
  ///
  /// In en, this message translates to:
  /// **'Grid view'**
  String get ocrGridView;

  /// No description provided for @ocrLongPressToReorder.
  ///
  /// In en, this message translates to:
  /// **'Long press and drag to reorder'**
  String get ocrLongPressToReorder;

  /// No description provided for @ocrClearAction.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get ocrClearAction;

  /// No description provided for @ocrRemoveImage.
  ///
  /// In en, this message translates to:
  /// **'Remove image'**
  String get ocrRemoveImage;

  /// No description provided for @ocrLegacyModelHint.
  ///
  /// In en, this message translates to:
  /// **'The previous task used model {modelId}. Choose a provider and model again.'**
  String ocrLegacyModelHint(Object modelId);

  /// No description provided for @ocrLegacyModelPositionInvalid.
  ///
  /// In en, this message translates to:
  /// **'The model position in the previous retry record is invalid. Choose a model again.'**
  String get ocrLegacyModelPositionInvalid;

  /// No description provided for @ocrLegacyModelPositionConfirm.
  ///
  /// In en, this message translates to:
  /// **'The previous retry record saved only the model position. Confirm the current model before continuing.'**
  String get ocrLegacyModelPositionConfirm;

  /// No description provided for @ocrModelUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The original OCR provider or model is no longer available. Choose another one.'**
  String get ocrModelUnavailable;

  /// No description provided for @ocrModelLabel.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get ocrModelLabel;

  /// No description provided for @ocrConfigure.
  ///
  /// In en, this message translates to:
  /// **'Configure'**
  String get ocrConfigure;

  /// No description provided for @ocrSelectModel.
  ///
  /// In en, this message translates to:
  /// **'Select a model'**
  String get ocrSelectModel;

  /// No description provided for @ocrInstructionLabel.
  ///
  /// In en, this message translates to:
  /// **'Instruction'**
  String get ocrInstructionLabel;

  /// No description provided for @ocrManageInstructions.
  ///
  /// In en, this message translates to:
  /// **'Manage recognition instructions'**
  String get ocrManageInstructions;

  /// No description provided for @ocrInstructionManageGuidance.
  ///
  /// In en, this message translates to:
  /// **'These instructions apply to all recognition models. If none is selected, no custom instruction is added; the default OCR prompt is still used.'**
  String get ocrInstructionManageGuidance;

  /// No description provided for @ocrInstructionManageEmpty.
  ///
  /// In en, this message translates to:
  /// **'No instructions yet'**
  String get ocrInstructionManageEmpty;

  /// No description provided for @ocrInstructionEditTooltip.
  ///
  /// In en, this message translates to:
  /// **'Edit instruction'**
  String get ocrInstructionEditTooltip;

  /// No description provided for @ocrInstructionDeleteTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete instruction'**
  String get ocrInstructionDeleteTooltip;

  /// No description provided for @ocrInstructionAdd.
  ///
  /// In en, this message translates to:
  /// **'Add instruction'**
  String get ocrInstructionAdd;

  /// No description provided for @ocrInstructionEditorEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit instruction'**
  String get ocrInstructionEditorEditTitle;

  /// No description provided for @ocrInstructionNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Instruction name (optional)'**
  String get ocrInstructionNameLabel;

  /// No description provided for @ocrInstructionContentLabel.
  ///
  /// In en, this message translates to:
  /// **'Instruction content'**
  String get ocrInstructionContentLabel;

  /// No description provided for @ocrBatchMode.
  ///
  /// In en, this message translates to:
  /// **'Batch mode'**
  String get ocrBatchMode;

  /// No description provided for @ocrMergeRecognition.
  ///
  /// In en, this message translates to:
  /// **'Combine results'**
  String get ocrMergeRecognition;

  /// No description provided for @ocrRecognizeEachImage.
  ///
  /// In en, this message translates to:
  /// **'Recognize each image separately'**
  String get ocrRecognizeEachImage;

  /// No description provided for @ocrMaxConcurrency.
  ///
  /// In en, this message translates to:
  /// **'Up to 2 concurrent requests'**
  String get ocrMaxConcurrency;

  /// No description provided for @ocrConcurrencyOption.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} concurrent request} other{{count} concurrent requests}}'**
  String ocrConcurrencyOption(num count);

  /// No description provided for @ocrConcurrencyStatus.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} concurrent request} other{{count} concurrent requests}}'**
  String ocrConcurrencyStatus(num count);

  /// No description provided for @ocrRetryCompletedHint.
  ///
  /// In en, this message translates to:
  /// **'Completed pages are kept; retry submits only unfinished pages.'**
  String get ocrRetryCompletedHint;

  /// No description provided for @ocrTakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get ocrTakePhoto;

  /// No description provided for @ocrChooseFromAlbum.
  ///
  /// In en, this message translates to:
  /// **'Choose from album'**
  String get ocrChooseFromAlbum;

  /// No description provided for @ocrNoImagesSelected.
  ///
  /// In en, this message translates to:
  /// **'No images selected'**
  String get ocrNoImagesSelected;

  /// No description provided for @ocrSelectImagesHint.
  ///
  /// In en, this message translates to:
  /// **'Take a photo or select multiple images from your album to recognize.'**
  String get ocrSelectImagesHint;

  /// No description provided for @ocrRechooseRequiredImages.
  ///
  /// In en, this message translates to:
  /// **'Select all {count, plural, one{{count} image} other{{count} images}} again before retrying.'**
  String ocrRechooseRequiredImages(num count);

  /// No description provided for @ocrImageLabel.
  ///
  /// In en, this message translates to:
  /// **'Image {index}'**
  String ocrImageLabel(Object index);

  /// No description provided for @ocrImageFileName.
  ///
  /// In en, this message translates to:
  /// **'Image_{index}.{format}'**
  String ocrImageFileName(Object format, Object index);

  /// No description provided for @ocrPreviewInvalidIndex.
  ///
  /// In en, this message translates to:
  /// **'Invalid image index'**
  String get ocrPreviewInvalidIndex;

  /// No description provided for @ocrViewErrorDetails.
  ///
  /// In en, this message translates to:
  /// **'View error details'**
  String get ocrViewErrorDetails;

  /// No description provided for @ocrConfirmModel.
  ///
  /// In en, this message translates to:
  /// **'Confirm this model'**
  String get ocrConfirmModel;

  /// No description provided for @ocrSelectedImagesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} image selected} other{{count} images selected}}'**
  String ocrSelectedImagesCount(num count);

  /// No description provided for @ocrPreparingImages.
  ///
  /// In en, this message translates to:
  /// **'Preparing images…'**
  String get ocrPreparingImages;

  /// No description provided for @ocrSavingRetryImages.
  ///
  /// In en, this message translates to:
  /// **'Saving retry images…'**
  String get ocrSavingRetryImages;

  /// No description provided for @ocrRecognizing.
  ///
  /// In en, this message translates to:
  /// **'Recognizing…'**
  String get ocrRecognizing;

  /// No description provided for @ocrReadingRetryImages.
  ///
  /// In en, this message translates to:
  /// **'Reading retry images…'**
  String get ocrReadingRetryImages;

  /// No description provided for @ocrImportingImages.
  ///
  /// In en, this message translates to:
  /// **'Importing images…'**
  String get ocrImportingImages;

  /// No description provided for @ocrStartRecognition.
  ///
  /// In en, this message translates to:
  /// **'Start recognition'**
  String get ocrStartRecognition;

  /// No description provided for @ocrSaveTo.
  ///
  /// In en, this message translates to:
  /// **'Save to'**
  String get ocrSaveTo;

  /// No description provided for @ocrRootDirectory.
  ///
  /// In en, this message translates to:
  /// **'Root directory'**
  String get ocrRootDirectory;

  /// No description provided for @ocrChooseSaveFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose a folder to save to'**
  String get ocrChooseSaveFolder;

  /// No description provided for @ocrChooseImageSource.
  ///
  /// In en, this message translates to:
  /// **'Choose image source'**
  String get ocrChooseImageSource;

  /// No description provided for @ocrChooseAppAlbum.
  ///
  /// In en, this message translates to:
  /// **'Choose from app album'**
  String get ocrChooseAppAlbum;

  /// No description provided for @ocrAppAlbumDescription.
  ///
  /// In en, this message translates to:
  /// **'Choose images already saved in the app'**
  String get ocrAppAlbumDescription;

  /// No description provided for @ocrChooseSystemAlbum.
  ///
  /// In en, this message translates to:
  /// **'Choose from system album'**
  String get ocrChooseSystemAlbum;

  /// No description provided for @ocrSystemAlbumDescription.
  ///
  /// In en, this message translates to:
  /// **'Browse and choose images on this device'**
  String get ocrSystemAlbumDescription;

  /// No description provided for @ocrTakePhotoFailed.
  ///
  /// In en, this message translates to:
  /// **'Taking photo failed: {error}'**
  String ocrTakePhotoFailed(Object error);

  /// No description provided for @ocrChooseImageFailed.
  ///
  /// In en, this message translates to:
  /// **'Selecting image failed: {error}'**
  String ocrChooseImageFailed(Object error);

  /// No description provided for @ocrImagesLoaded.
  ///
  /// In en, this message translates to:
  /// **'Loaded {count, plural, one{{count} image} other{{count} images}}'**
  String ocrImagesLoaded(num count);

  /// No description provided for @ocrProcessImageFailed.
  ///
  /// In en, this message translates to:
  /// **'Processing image failed: {error}'**
  String ocrProcessImageFailed(Object error);

  /// No description provided for @ocrUnknownSourceImageCount.
  ///
  /// In en, this message translates to:
  /// **'Cannot determine the original image count'**
  String get ocrUnknownSourceImageCount;

  /// No description provided for @ocrConfirmClear.
  ///
  /// In en, this message translates to:
  /// **'Confirm clear'**
  String get ocrConfirmClear;

  /// No description provided for @ocrRetryUnavailableConfirmClear.
  ///
  /// In en, this message translates to:
  /// **'The original OCR image cache is unavailable and its image count cannot be recovered. Clearing will reset the old retry state. Select all images for this OCR task again.'**
  String get ocrRetryUnavailableConfirmClear;

  /// No description provided for @ocrConfirmClearSelected.
  ///
  /// In en, this message translates to:
  /// **'Clear the selected OCR images?'**
  String get ocrConfirmClearSelected;

  /// No description provided for @ocrCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get ocrCancel;

  /// No description provided for @ocrConfirmResetAndReselect.
  ///
  /// In en, this message translates to:
  /// **'Reset and select images again'**
  String get ocrConfirmResetAndReselect;

  /// No description provided for @ocrRequestCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to check the OCR request. Check the model parameters.'**
  String get ocrRequestCheckFailed;

  /// No description provided for @ocrCancelledAdjustAndRetry.
  ///
  /// In en, this message translates to:
  /// **'Recognition was cancelled. Adjust the provider/model request size or image quality, then try again.'**
  String get ocrCancelledAdjustAndRetry;

  /// No description provided for @ocrRequestSizeExceededTitle.
  ///
  /// In en, this message translates to:
  /// **'OCR request exceeds the configured size'**
  String get ocrRequestSizeExceededTitle;

  /// No description provided for @ocrRequestSizeExceededBody.
  ///
  /// In en, this message translates to:
  /// **'The request is about {requestSize} MiB, which exceeds the configured {limit} MiB limit.'**
  String ocrRequestSizeExceededBody(Object limit, Object requestSize);

  /// No description provided for @ocrRequestSizeHelp.
  ///
  /// In en, this message translates to:
  /// **'Adjust the request size in provider defaults or model overrides, or choose a different image quality. After changing quality, clear and import the images again.'**
  String get ocrRequestSizeHelp;

  /// No description provided for @ocrShrinkCopiesAndRetry.
  ///
  /// In en, this message translates to:
  /// **'Create smaller copies and retry'**
  String get ocrShrinkCopiesAndRetry;

  /// No description provided for @ocrUsePerImageMode.
  ///
  /// In en, this message translates to:
  /// **'Use per-image recognition'**
  String get ocrUsePerImageMode;

  /// No description provided for @ocrGotIt.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get ocrGotIt;

  /// No description provided for @ocrWaitForImport.
  ///
  /// In en, this message translates to:
  /// **'Wait for image import to finish before starting recognition.'**
  String get ocrWaitForImport;

  /// No description provided for @ocrWaitForRetryImages.
  ///
  /// In en, this message translates to:
  /// **'Reading retry images. Please wait.'**
  String get ocrWaitForRetryImages;

  /// No description provided for @ocrConfigureProviderModel.
  ///
  /// In en, this message translates to:
  /// **'Configure an OCR provider and model in Settings first.'**
  String get ocrConfigureProviderModel;

  /// No description provided for @ocrReselectProviderModel.
  ///
  /// In en, this message translates to:
  /// **'Select an OCR provider and model again.'**
  String get ocrReselectProviderModel;

  /// No description provided for @ocrConfirmLegacyModel.
  ///
  /// In en, this message translates to:
  /// **'Confirm the OCR model from the previous retry record first.'**
  String get ocrConfirmLegacyModel;

  /// No description provided for @ocrRetryImagesUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The original OCR image cache is unavailable. Clear the task and select all images again.'**
  String get ocrRetryImagesUnavailable;

  /// No description provided for @ocrRetryImageCountUnknown.
  ///
  /// In en, this message translates to:
  /// **'The original OCR image cache is unavailable and its image count is unknown. Reset and select all images for this OCR task again.'**
  String get ocrRetryImageCountUnknown;

  /// No description provided for @ocrRetryImageReset.
  ///
  /// In en, this message translates to:
  /// **'The previous retry input was reset. Select all images for this OCR task again.'**
  String get ocrRetryImageReset;

  /// No description provided for @ocrRetryImagesUnreadable.
  ///
  /// In en, this message translates to:
  /// **'The original OCR image cache could not be read. Clear the task and select all images again.'**
  String get ocrRetryImagesUnreadable;

  /// No description provided for @ocrRetryImagesMissing.
  ///
  /// In en, this message translates to:
  /// **'The original OCR image cache is missing or damaged. Clear the task and select all images again.'**
  String get ocrRetryImagesMissing;

  /// No description provided for @ocrImageListChanged.
  ///
  /// In en, this message translates to:
  /// **'The image list changed. Start recognition again.'**
  String get ocrImageListChanged;

  /// No description provided for @ocrReadInstructionFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to read the recognition instruction. Try again.'**
  String get ocrReadInstructionFailed;

  /// No description provided for @ocrErrorDetails.
  ///
  /// In en, this message translates to:
  /// **'Error details'**
  String get ocrErrorDetails;

  /// No description provided for @ocrRequestHeading.
  ///
  /// In en, this message translates to:
  /// **'Request'**
  String get ocrRequestHeading;

  /// No description provided for @ocrResponseHeading.
  ///
  /// In en, this message translates to:
  /// **'Response'**
  String get ocrResponseHeading;

  /// No description provided for @ocrNoDetails.
  ///
  /// In en, this message translates to:
  /// **'No details available'**
  String get ocrNoDetails;

  /// No description provided for @ocrImageLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to load image'**
  String get ocrImageLoadFailed;

  /// No description provided for @ocrCrop.
  ///
  /// In en, this message translates to:
  /// **'Crop'**
  String get ocrCrop;

  /// No description provided for @ocrEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get ocrEdit;

  /// No description provided for @ocrProcessingOcrFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to process the OCR images. Please try again.'**
  String get ocrProcessingOcrFailed;

  /// No description provided for @settingsPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsPageTitle;

  /// No description provided for @settingsSectionGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get settingsSectionGeneral;

  /// No description provided for @settingsSectionProviders.
  ///
  /// In en, this message translates to:
  /// **'Providers'**
  String get settingsSectionProviders;

  /// No description provided for @settingsSectionSystemAssistant.
  ///
  /// In en, this message translates to:
  /// **'System Assistants'**
  String get settingsSectionSystemAssistant;

  /// No description provided for @settingsSectionContextManagement.
  ///
  /// In en, this message translates to:
  /// **'Context Management'**
  String get settingsSectionContextManagement;

  /// No description provided for @settingsSectionManagement.
  ///
  /// In en, this message translates to:
  /// **'Management'**
  String get settingsSectionManagement;

  /// No description provided for @settingsSectionAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsSectionAbout;

  /// No description provided for @settingsBackupRestore.
  ///
  /// In en, this message translates to:
  /// **'Backup and Restore'**
  String get settingsBackupRestore;

  /// No description provided for @settingsCookies.
  ///
  /// In en, this message translates to:
  /// **'Cookies and Browser Data'**
  String get settingsCookies;

  /// No description provided for @settingsAppLogs.
  ///
  /// In en, this message translates to:
  /// **'App Logs'**
  String get settingsAppLogs;

  /// No description provided for @settingsThemeDisplay.
  ///
  /// In en, this message translates to:
  /// **'Theme and Display'**
  String get settingsThemeDisplay;

  /// No description provided for @settingsTaskNotifications.
  ///
  /// In en, this message translates to:
  /// **'Task Completion Notifications'**
  String get settingsTaskNotifications;

  /// No description provided for @settingsBackgroundOptimization.
  ///
  /// In en, this message translates to:
  /// **'Background Operation Optimization'**
  String get settingsBackgroundOptimization;

  /// No description provided for @aboutVersionInfo.
  ///
  /// In en, this message translates to:
  /// **'View version information'**
  String get aboutVersionInfo;

  /// No description provided for @aboutCheckUpdates.
  ///
  /// In en, this message translates to:
  /// **'Check for Updates'**
  String get aboutCheckUpdates;

  /// No description provided for @aboutNewVersionFound.
  ///
  /// In en, this message translates to:
  /// **'New version {version} available'**
  String aboutNewVersionFound(Object version);

  /// No description provided for @aboutNewVersion.
  ///
  /// In en, this message translates to:
  /// **'New Version'**
  String get aboutNewVersion;

  /// No description provided for @aboutPreviewUpdates.
  ///
  /// In en, this message translates to:
  /// **'Preview Updates'**
  String get aboutPreviewUpdates;

  /// No description provided for @aboutPreviewUpdatesDescription.
  ///
  /// In en, this message translates to:
  /// **'Enable checks for preview releases'**
  String get aboutPreviewUpdatesDescription;

  /// No description provided for @aboutProjectHome.
  ///
  /// In en, this message translates to:
  /// **'Project Home'**
  String get aboutProjectHome;

  /// No description provided for @aboutFeedback.
  ///
  /// In en, this message translates to:
  /// **'Report an Issue'**
  String get aboutFeedback;

  /// No description provided for @aboutPrivacyPolicy.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get aboutPrivacyPolicy;

  /// No description provided for @aboutOpenSourceAgreement.
  ///
  /// In en, this message translates to:
  /// **'Open Source Agreement'**
  String get aboutOpenSourceAgreement;

  /// No description provided for @aboutOpenSourceLicenses.
  ///
  /// In en, this message translates to:
  /// **'Open Source Licenses'**
  String get aboutOpenSourceLicenses;

  /// No description provided for @aboutCheckingUpdates.
  ///
  /// In en, this message translates to:
  /// **'Checking for updates…'**
  String get aboutCheckingUpdates;

  /// No description provided for @aboutUpToDate.
  ///
  /// In en, this message translates to:
  /// **'You are using the latest version'**
  String get aboutUpToDate;

  /// No description provided for @aboutUpdateNetworkError.
  ///
  /// In en, this message translates to:
  /// **'Network error: {details}'**
  String aboutUpdateNetworkError(Object details);

  /// No description provided for @aboutUpdateHttpError.
  ///
  /// In en, this message translates to:
  /// **'Update check failed with HTTP status {statusCode}.'**
  String aboutUpdateHttpError(Object statusCode);

  /// No description provided for @aboutUpdateInvalidResponse.
  ///
  /// In en, this message translates to:
  /// **'The update server returned an unexpected response.'**
  String get aboutUpdateInvalidResponse;

  /// No description provided for @aboutUpdateCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'The update check failed. Please try again.'**
  String get aboutUpdateCheckFailed;

  /// No description provided for @topicAssistantUpdateCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Assistant update check failed: {error}'**
  String topicAssistantUpdateCheckFailed(Object error);

  /// No description provided for @aboutPrivacyContent.
  ///
  /// In en, this message translates to:
  /// **'Stroom respects and protects the privacy of everyone who uses the service.\n\n1. Camera permission: Used only to take photos. No image data is collected or uploaded.\n\n2. Photo library permission: Used only to choose and save photos. All photos are stored locally on your device.\n\n3. Data security: All photos you take are stored locally on your device. We do not access or upload your data.\n\n4. Third-party services: This app contains no third-party analytics or advertising services.\n\nContact us if you have questions.'**
  String get aboutPrivacyContent;

  /// No description provided for @aboutClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get aboutClose;

  /// No description provided for @contextToolPruneTitle.
  ///
  /// In en, this message translates to:
  /// **'Automatically prune tool results (Prune)'**
  String get contextToolPruneTitle;

  /// No description provided for @contextCompactionTriggerSettings.
  ///
  /// In en, this message translates to:
  /// **'Compaction Trigger Settings'**
  String get contextCompactionTriggerSettings;

  /// No description provided for @contextCompactionDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled (compaction will not run)'**
  String get contextCompactionDisabled;

  /// No description provided for @contextGlobalTriggerPercent.
  ///
  /// In en, this message translates to:
  /// **'Global trigger {percent}%'**
  String contextGlobalTriggerPercent(Object percent);

  /// No description provided for @contextModelOverrideCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} model-specific override} other{{count} model-specific overrides}}'**
  String contextModelOverrideCount(num count);

  /// No description provided for @contextCompressionTriggerTitle.
  ///
  /// In en, this message translates to:
  /// **'Compaction Trigger Settings'**
  String get contextCompressionTriggerTitle;

  /// No description provided for @contextAutoCompaction.
  ///
  /// In en, this message translates to:
  /// **'Automatic Context Compaction'**
  String get contextAutoCompaction;

  /// No description provided for @contextAutoCompactionDisabled.
  ///
  /// In en, this message translates to:
  /// **'When disabled, compaction will not run for any model.'**
  String get contextAutoCompactionDisabled;

  /// No description provided for @contextGlobalTrigger.
  ///
  /// In en, this message translates to:
  /// **'Global trigger percentage'**
  String get contextGlobalTrigger;

  /// No description provided for @contextGlobalTriggerDescription.
  ///
  /// In en, this message translates to:
  /// **'Models without an individual setting use this percentage of the model context window as the compaction trigger.'**
  String get contextGlobalTriggerDescription;

  /// No description provided for @contextResetPercent.
  ///
  /// In en, this message translates to:
  /// **'Reset to {percent}%'**
  String contextResetPercent(Object percent);

  /// No description provided for @contextPerModelSettings.
  ///
  /// In en, this message translates to:
  /// **'Per-model settings'**
  String get contextPerModelSettings;

  /// No description provided for @contextNoConfiguredModels.
  ///
  /// In en, this message translates to:
  /// **'No configured models'**
  String get contextNoConfiguredModels;

  /// No description provided for @contextIndependentThreshold.
  ///
  /// In en, this message translates to:
  /// **'Independent threshold: {threshold} tokens'**
  String contextIndependentThreshold(Object threshold);

  /// No description provided for @contextEnterIndependentThreshold.
  ///
  /// In en, this message translates to:
  /// **'Enter an independent threshold below'**
  String get contextEnterIndependentThreshold;

  /// No description provided for @contextFollowGlobalPercent.
  ///
  /// In en, this message translates to:
  /// **'Follow global {percent}%'**
  String contextFollowGlobalPercent(Object percent);

  /// No description provided for @contextThresholdField.
  ///
  /// In en, this message translates to:
  /// **'Independent threshold (tokens)'**
  String get contextThresholdField;

  /// No description provided for @contextThresholdHint.
  ///
  /// In en, this message translates to:
  /// **'For example, 48000 (token count, not a percentage)'**
  String get contextThresholdHint;

  /// No description provided for @contextPercentField.
  ///
  /// In en, this message translates to:
  /// **'Percentage'**
  String get contextPercentField;

  /// No description provided for @contextPercentHint.
  ///
  /// In en, this message translates to:
  /// **'For example, {percent}'**
  String contextPercentHint(Object percent);

  /// No description provided for @versionInfoTitle.
  ///
  /// In en, this message translates to:
  /// **'Version information'**
  String get versionInfoTitle;

  /// No description provided for @versionNumberLabel.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get versionNumberLabel;

  /// No description provided for @versionReleaseTimeLabel.
  ///
  /// In en, this message translates to:
  /// **'Release time'**
  String get versionReleaseTimeLabel;

  /// No description provided for @versionLocalBuild.
  ///
  /// In en, this message translates to:
  /// **'Local build'**
  String get versionLocalBuild;

  /// No description provided for @versionReleaseNotesLabel.
  ///
  /// In en, this message translates to:
  /// **'Release notes'**
  String get versionReleaseNotesLabel;

  /// No description provided for @versionClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get versionClose;

  /// No description provided for @updateDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'New version available'**
  String get updateDialogTitle;

  /// No description provided for @updateLatestVersionLabel.
  ///
  /// In en, this message translates to:
  /// **'Latest version'**
  String get updateLatestVersionLabel;

  /// No description provided for @updateSelectedVersionLabel.
  ///
  /// In en, this message translates to:
  /// **'Selected version'**
  String get updateSelectedVersionLabel;

  /// No description provided for @updateReleaseNotesLabel.
  ///
  /// In en, this message translates to:
  /// **'Release notes'**
  String get updateReleaseNotesLabel;

  /// No description provided for @updateInstalling.
  ///
  /// In en, this message translates to:
  /// **'Installing…'**
  String get updateInstalling;

  /// No description provided for @updateDownloadComplete.
  ///
  /// In en, this message translates to:
  /// **'Download complete'**
  String get updateDownloadComplete;

  /// No description provided for @appUpdateReadyTitle.
  ///
  /// In en, this message translates to:
  /// **'Update ready'**
  String get appUpdateReadyTitle;

  /// No description provided for @appUpdateFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Update failed'**
  String get appUpdateFailedTitle;

  /// No description provided for @appUpdateVerificationFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Update verification failed'**
  String get appUpdateVerificationFailedTitle;

  /// No description provided for @appUpdateVerificationRetryAction.
  ///
  /// In en, this message translates to:
  /// **'Download again'**
  String get appUpdateVerificationRetryAction;

  /// No description provided for @appUpdateVerificationFailedStatus.
  ///
  /// In en, this message translates to:
  /// **'Update verification failed'**
  String get appUpdateVerificationFailedStatus;

  /// No description provided for @appUpdateOpenAction.
  ///
  /// In en, this message translates to:
  /// **'View update'**
  String get appUpdateOpenAction;

  /// No description provided for @appUpdateRetryAction.
  ///
  /// In en, this message translates to:
  /// **'Retry download'**
  String get appUpdateRetryAction;

  /// No description provided for @appUpdateReadyStatus.
  ///
  /// In en, this message translates to:
  /// **'Ready to install'**
  String get appUpdateReadyStatus;

  /// No description provided for @appUpdateFailedStatus.
  ///
  /// In en, this message translates to:
  /// **'Download failed'**
  String get appUpdateFailedStatus;

  /// No description provided for @updateClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get updateClose;

  /// No description provided for @updateManualInstall.
  ///
  /// In en, this message translates to:
  /// **'Install manually'**
  String get updateManualInstall;

  /// No description provided for @updateOpenInstaller.
  ///
  /// In en, this message translates to:
  /// **'Open installer'**
  String get updateOpenInstaller;

  /// No description provided for @updateRetryDownload.
  ///
  /// In en, this message translates to:
  /// **'Retry download'**
  String get updateRetryDownload;

  /// No description provided for @updateSkipVersion.
  ///
  /// In en, this message translates to:
  /// **'Skip this version'**
  String get updateSkipVersion;

  /// No description provided for @updateRemindLater.
  ///
  /// In en, this message translates to:
  /// **'Remind me later'**
  String get updateRemindLater;

  /// No description provided for @updateOpenBrowser.
  ///
  /// In en, this message translates to:
  /// **'Download in browser'**
  String get updateOpenBrowser;

  /// No description provided for @updateNow.
  ///
  /// In en, this message translates to:
  /// **'Download update'**
  String get updateNow;

  /// No description provided for @updatePreviewBadge.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get updatePreviewBadge;

  /// No description provided for @updateLatestBadge.
  ///
  /// In en, this message translates to:
  /// **'Latest'**
  String get updateLatestBadge;

  /// No description provided for @updateSelectVersion.
  ///
  /// In en, this message translates to:
  /// **'Select version'**
  String get updateSelectVersion;

  /// No description provided for @updateDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading update…'**
  String get updateDownloading;

  /// No description provided for @updateVerifying.
  ///
  /// In en, this message translates to:
  /// **'Verifying update…'**
  String get updateVerifying;

  /// No description provided for @updateCancelDownload.
  ///
  /// In en, this message translates to:
  /// **'Cancel download'**
  String get updateCancelDownload;

  /// No description provided for @updateDownloadInBackground.
  ///
  /// In en, this message translates to:
  /// **'Download in background'**
  String get updateDownloadInBackground;

  /// No description provided for @updateCheckNetworkError.
  ///
  /// In en, this message translates to:
  /// **'Network error: {details}'**
  String updateCheckNetworkError(Object details);

  /// No description provided for @updateCheckHttpFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to check for updates: HTTP {statusCode}'**
  String updateCheckHttpFailed(Object statusCode);

  /// No description provided for @updateCheckInvalidResponse.
  ///
  /// In en, this message translates to:
  /// **'Failed to check for updates: the server returned unrecognized data'**
  String get updateCheckInvalidResponse;

  /// No description provided for @updateDownloadUrlUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The download URL is unavailable.'**
  String get updateDownloadUrlUnavailable;

  /// No description provided for @updateNoDirectDownloadLink.
  ///
  /// In en, this message translates to:
  /// **'There is no direct download link for this platform. Download it in a browser.'**
  String get updateNoDirectDownloadLink;

  /// No description provided for @updateAutomaticInstallFailed.
  ///
  /// In en, this message translates to:
  /// **'Automatic installation failed: {details}'**
  String updateAutomaticInstallFailed(Object details);

  /// No description provided for @updateDownloadHttpFailed.
  ///
  /// In en, this message translates to:
  /// **'Download failed: HTTP {statusCode}'**
  String updateDownloadHttpFailed(Object statusCode);

  /// No description provided for @updateDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Download failed: {details}'**
  String updateDownloadFailed(Object details);

  /// No description provided for @updateInstallFailed.
  ///
  /// In en, this message translates to:
  /// **'Installation failed: {details}'**
  String updateInstallFailed(Object details);

  /// No description provided for @updateFailed.
  ///
  /// In en, this message translates to:
  /// **'Update failed: {details}'**
  String updateFailed(Object details);

  /// No description provided for @updateManualInstallFileError.
  ///
  /// In en, this message translates to:
  /// **'Could not open the file. Install it manually: {path}'**
  String updateManualInstallFileError(Object path);

  /// No description provided for @updateApkInstallFailed.
  ///
  /// In en, this message translates to:
  /// **'Installation failed. Open the APK manually: {details}'**
  String updateApkInstallFailed(Object details);

  /// No description provided for @updateApkInstallFailedNoDetails.
  ///
  /// In en, this message translates to:
  /// **'Installation failed. Open the APK manually.'**
  String get updateApkInstallFailedNoDetails;

  /// No description provided for @updateApkInstallerUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Could not find an app to install this APK. Open it manually.'**
  String get updateApkInstallerUnavailable;

  /// No description provided for @updateApkInstallPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Allow Stroom to install unknown apps in system settings.'**
  String get updateApkInstallPermissionDenied;

  /// No description provided for @updateRestartDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'App updated'**
  String get updateRestartDialogTitle;

  /// No description provided for @updateRestartDialogBody.
  ///
  /// In en, this message translates to:
  /// **'The app has been updated. Restart the app to ensure stability.'**
  String get updateRestartDialogBody;

  /// No description provided for @updateRestartDialogLater.
  ///
  /// In en, this message translates to:
  /// **'Restart Later'**
  String get updateRestartDialogLater;

  /// No description provided for @updateRestartDialogNow.
  ///
  /// In en, this message translates to:
  /// **'Restart Now'**
  String get updateRestartDialogNow;

  /// No description provided for @contextCompactionHistoryIntro.
  ///
  /// In en, this message translates to:
  /// **'Conversation history to condense:'**
  String get contextCompactionHistoryIntro;

  /// No description provided for @contextCompactionUserRole.
  ///
  /// In en, this message translates to:
  /// **'User'**
  String get contextCompactionUserRole;

  /// No description provided for @contextCompactionAssistantRole.
  ///
  /// In en, this message translates to:
  /// **'Assistant'**
  String get contextCompactionAssistantRole;

  /// No description provided for @contextCompactionToolCall.
  ///
  /// In en, this message translates to:
  /// **'{role} called tool {toolName}: {result}'**
  String contextCompactionToolCall(Object result, Object role, Object toolName);

  /// No description provided for @contextCompactionFinalInstruction.
  ///
  /// In en, this message translates to:
  /// **'Condense the conversation history above into an anchored summary, following the template exactly.'**
  String get contextCompactionFinalInstruction;

  /// No description provided for @ocrImageEmpty.
  ///
  /// In en, this message translates to:
  /// **'The image is empty. Select it again.'**
  String get ocrImageEmpty;

  /// No description provided for @ocrImageUnsupportedFormat.
  ///
  /// In en, this message translates to:
  /// **'This image format is not supported. Convert it to PNG, JPEG, or WebP and try again.'**
  String get ocrImageUnsupportedFormat;

  /// No description provided for @ocrImageUnsupportedSpecialFormat.
  ///
  /// In en, this message translates to:
  /// **'HEIC, SVG, and TIFF images are not supported yet. Convert the image to PNG, JPEG, or WebP and try again.'**
  String get ocrImageUnsupportedSpecialFormat;

  /// No description provided for @ocrImageDecodeFailed.
  ///
  /// In en, this message translates to:
  /// **'The image is damaged or cannot be decoded. Select it again, or convert it to PNG, JPEG, or WebP and try again.'**
  String get ocrImageDecodeFailed;

  /// No description provided for @ocrImageDimensionsTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The image resolution is too large. OCR supports up to 50 million pixels per image. Resize it and try again.'**
  String get ocrImageDimensionsTooLarge;

  /// No description provided for @ocrImageOrientationPngTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The PNG needed to correct this image orientation would exceed the OCR request size limit. Resize the image and try again.'**
  String get ocrImageOrientationPngTooLarge;

  /// No description provided for @ocrImageOrientationFailed.
  ///
  /// In en, this message translates to:
  /// **'The image orientation could not be corrected. Convert it to PNG, JPEG, or WebP and try again.'**
  String get ocrImageOrientationFailed;

  /// No description provided for @ocrImagePreparationFailed.
  ///
  /// In en, this message translates to:
  /// **'The image could not be processed. Select it again and try again.'**
  String get ocrImagePreparationFailed;

  /// No description provided for @homeTitle.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get homeTitle;

  /// No description provided for @homeAllTools.
  ///
  /// In en, this message translates to:
  /// **'All tools'**
  String get homeAllTools;

  /// No description provided for @homeOcrTitle.
  ///
  /// In en, this message translates to:
  /// **'Text recognition'**
  String get homeOcrTitle;

  /// No description provided for @homeAsrTitle.
  ///
  /// In en, this message translates to:
  /// **'Speech to text'**
  String get homeAsrTitle;

  /// No description provided for @homeWebDownloadTitle.
  ///
  /// In en, this message translates to:
  /// **'Download web media'**
  String get homeWebDownloadTitle;

  /// No description provided for @homeAudioSeparationTitle.
  ///
  /// In en, this message translates to:
  /// **'Extract audio'**
  String get homeAudioSeparationTitle;

  /// No description provided for @homeTtsTitle.
  ///
  /// In en, this message translates to:
  /// **'Text to speech'**
  String get homeTtsTitle;

  /// No description provided for @homeChartsTitle.
  ///
  /// In en, this message translates to:
  /// **'Chart maker'**
  String get homeChartsTitle;

  /// No description provided for @homeMathTitle.
  ///
  /// In en, this message translates to:
  /// **'Math plotting'**
  String get homeMathTitle;

  /// No description provided for @homeAnkiTitle.
  ///
  /// In en, this message translates to:
  /// **'Anki flashcards'**
  String get homeAnkiTitle;

  /// No description provided for @homeTaskFlowTitle.
  ///
  /// In en, this message translates to:
  /// **'Task flows'**
  String get homeTaskFlowTitle;

  /// No description provided for @homeRecentTasks.
  ///
  /// In en, this message translates to:
  /// **'Recent tasks'**
  String get homeRecentTasks;

  /// No description provided for @homeViewAll.
  ///
  /// In en, this message translates to:
  /// **'View all'**
  String get homeViewAll;

  /// No description provided for @statusInProgress.
  ///
  /// In en, this message translates to:
  /// **'In progress'**
  String get statusInProgress;

  /// No description provided for @statusCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get statusCompleted;

  /// No description provided for @statusFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get statusFailed;

  /// No description provided for @navHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// No description provided for @navChat.
  ///
  /// In en, this message translates to:
  /// **'Chat'**
  String get navChat;

  /// No description provided for @navFiles.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get navFiles;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @conversationsTitle.
  ///
  /// In en, this message translates to:
  /// **'Conversation history'**
  String get conversationsTitle;

  /// No description provided for @conversationNew.
  ///
  /// In en, this message translates to:
  /// **'New conversation'**
  String get conversationNew;

  /// No description provided for @conversationSelectTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a conversation'**
  String get conversationSelectTitle;

  /// No description provided for @topicSelectionEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No conversations yet'**
  String get topicSelectionEmptyTitle;

  /// No description provided for @topicSelectionEmptyMessage.
  ///
  /// In en, this message translates to:
  /// **'Create a new conversation to get started'**
  String get topicSelectionEmptyMessage;

  /// No description provided for @topicSelectionNewTopic.
  ///
  /// In en, this message translates to:
  /// **'New conversation'**
  String get topicSelectionNewTopic;

  /// No description provided for @topicSelectionNoAssistant.
  ///
  /// In en, this message translates to:
  /// **'No assistant selected'**
  String get topicSelectionNoAssistant;

  /// No description provided for @topicSelectionBackToAssistants.
  ///
  /// In en, this message translates to:
  /// **'Back to assistant selection'**
  String get topicSelectionBackToAssistants;

  /// No description provided for @topicSelectionEditAssistant.
  ///
  /// In en, this message translates to:
  /// **'Edit assistant'**
  String get topicSelectionEditAssistant;

  /// No description provided for @topicSelectionReorderHint.
  ///
  /// In en, this message translates to:
  /// **'Long-press and drag to reorder conversations'**
  String get topicSelectionReorderHint;

  /// No description provided for @conversationDeleteNamed.
  ///
  /// In en, this message translates to:
  /// **'Delete conversation “{title}”? This cannot be undone.'**
  String conversationDeleteNamed(String title);

  /// No description provided for @conversationDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete conversation'**
  String get conversationDeleteTitle;

  /// Confirmation for deleting multiple conversations
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Delete the selected {count} conversation? This cannot be undone.} other{Delete the selected {count} conversations? This cannot be undone.}}'**
  String conversationDeleteMany(int count);

  /// No description provided for @actionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// No description provided for @actionDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get actionDelete;

  /// No description provided for @conversationRename.
  ///
  /// In en, this message translates to:
  /// **'Rename conversation'**
  String get conversationRename;

  /// No description provided for @conversationRenameHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a new name'**
  String get conversationRenameHint;

  /// No description provided for @actionConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get actionConfirm;

  /// No description provided for @conversationNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No matching conversations found'**
  String get conversationNoMatches;

  /// No description provided for @conversationEmpty.
  ///
  /// In en, this message translates to:
  /// **'No conversation history'**
  String get conversationEmpty;

  /// No description provided for @conversationSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search messages in all conversations...'**
  String get conversationSearchHint;

  /// Selected conversation count
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String conversationSelected(int count);

  /// No description provided for @conversationSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get conversationSearch;

  /// No description provided for @conversationDeleteSelected.
  ///
  /// In en, this message translates to:
  /// **'Delete selected'**
  String get conversationDeleteSelected;

  /// No description provided for @actionUnselect.
  ///
  /// In en, this message translates to:
  /// **'Cancel selection'**
  String get actionUnselect;

  /// No description provided for @actionSelect.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get actionSelect;

  /// Delete action with selected count
  ///
  /// In en, this message translates to:
  /// **'Delete {count}'**
  String conversationDeleteCount(int count);

  /// No description provided for @conversationPin.
  ///
  /// In en, this message translates to:
  /// **'Pin'**
  String get conversationPin;

  /// No description provided for @conversationUnpin.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get conversationUnpin;

  /// No description provided for @actionRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get actionRename;

  /// No description provided for @conversationAutoRename.
  ///
  /// In en, this message translates to:
  /// **'Auto-name'**
  String get conversationAutoRename;

  /// No description provided for @conversationTemporary.
  ///
  /// In en, this message translates to:
  /// **'Temporary conversation'**
  String get conversationTemporary;

  /// No description provided for @conversationSetTemporary.
  ///
  /// In en, this message translates to:
  /// **'Set as temporary conversation'**
  String get conversationSetTemporary;

  /// No description provided for @conversationCloseTemporary.
  ///
  /// In en, this message translates to:
  /// **'Close temporary conversation'**
  String get conversationCloseTemporary;

  /// No description provided for @conversationKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep conversation'**
  String get conversationKeep;

  /// No description provided for @conversationTemporaryStatus.
  ///
  /// In en, this message translates to:
  /// **'Temporary'**
  String get conversationTemporaryStatus;

  /// No description provided for @conversationTemporaryWarning.
  ///
  /// In en, this message translates to:
  /// **'Expiring soon'**
  String get conversationTemporaryWarning;

  /// No description provided for @conversationTemporaryExplanation.
  ///
  /// In en, this message translates to:
  /// **'This conversation will be deleted after one hour. Sending a message restarts the timer. Turn off temporary mode to keep it.'**
  String get conversationTemporaryExplanation;

  /// No description provided for @conversationEnableTemporary.
  ///
  /// In en, this message translates to:
  /// **'Enable temporary mode'**
  String get conversationEnableTemporary;

  /// No description provided for @chatLoadingConversation.
  ///
  /// In en, this message translates to:
  /// **'Loading conversation…'**
  String get chatLoadingConversation;

  /// No description provided for @chatEmptyConversation.
  ///
  /// In en, this message translates to:
  /// **'Start the conversation by sending a message.'**
  String get chatEmptyConversation;

  /// No description provided for @chatNoActiveConversation.
  ///
  /// In en, this message translates to:
  /// **'Choose or create a conversation to start chatting.'**
  String get chatNoActiveConversation;

  /// No description provided for @chatConversationLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load this conversation.'**
  String get chatConversationLoadError;

  /// No description provided for @chatRetryLoadConversation.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get chatRetryLoadConversation;

  /// No description provided for @taskListTitle.
  ///
  /// In en, this message translates to:
  /// **'Task list'**
  String get taskListTitle;

  /// No description provided for @taskListEmpty.
  ///
  /// In en, this message translates to:
  /// **'No tasks'**
  String get taskListEmpty;

  /// No description provided for @unifiedTaskListTabAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get unifiedTaskListTabAll;

  /// No description provided for @unifiedTaskListTabInProgress.
  ///
  /// In en, this message translates to:
  /// **'In progress'**
  String get unifiedTaskListTabInProgress;

  /// No description provided for @unifiedTaskListTabCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get unifiedTaskListTabCompleted;

  /// No description provided for @unifiedTaskListTabFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get unifiedTaskListTabFailed;

  /// No description provided for @unifiedTaskListTabStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get unifiedTaskListTabStopped;

  /// No description provided for @unifiedTaskListConfirmClear.
  ///
  /// In en, this message translates to:
  /// **'Confirm clear'**
  String get unifiedTaskListConfirmClear;

  /// No description provided for @unifiedTaskListConfirmClearFailedMessage.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to clear all failed tasks?'**
  String get unifiedTaskListConfirmClearFailedMessage;

  /// No description provided for @unifiedTaskListConfirmClearCompletedMessage.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to clear all completed tasks? This action cannot be undone.'**
  String get unifiedTaskListConfirmClearCompletedMessage;

  /// No description provided for @unifiedTaskListConfirmClearAllMessage.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to clear all tasks? This action cannot be undone.'**
  String get unifiedTaskListConfirmClearAllMessage;

  /// No description provided for @unifiedTaskListRetryCancelled.
  ///
  /// In en, this message translates to:
  /// **'Retry cancelled Task Flow runs'**
  String get unifiedTaskListRetryCancelled;

  /// No description provided for @unifiedTaskListRetryFailed.
  ///
  /// In en, this message translates to:
  /// **'Retry failed Task Flow runs'**
  String get unifiedTaskListRetryFailed;

  /// No description provided for @unifiedTaskListClearCancelled.
  ///
  /// In en, this message translates to:
  /// **'Clear cancelled Task Flow runs'**
  String get unifiedTaskListClearCancelled;

  /// No description provided for @unifiedTaskListConfirmRetry.
  ///
  /// In en, this message translates to:
  /// **'Confirm Task Flow retry'**
  String get unifiedTaskListConfirmRetry;

  /// No description provided for @unifiedTaskListConfirmRetryCancelledMessage.
  ///
  /// In en, this message translates to:
  /// **'Retry all {count} cancelled Task Flow runs? Original runs will be kept.'**
  String unifiedTaskListConfirmRetryCancelledMessage(int count);

  /// No description provided for @unifiedTaskListConfirmRetryFailedMessage.
  ///
  /// In en, this message translates to:
  /// **'Retry all {count} failed Task Flow runs? Original runs will be kept.'**
  String unifiedTaskListConfirmRetryFailedMessage(int count);

  /// No description provided for @unifiedTaskListConfirmClearCancelledMessage.
  ///
  /// In en, this message translates to:
  /// **'Clear all {count} cancelled Task Flow runs and their generated tasks? This action cannot be undone.'**
  String unifiedTaskListConfirmClearCancelledMessage(int count);

  /// No description provided for @unifiedTaskListBulkRetryResult.
  ///
  /// In en, this message translates to:
  /// **'Bulk retry finished: {succeeded} started, {failed} failed.'**
  String unifiedTaskListBulkRetryResult(int succeeded, int failed);

  /// No description provided for @unifiedTaskListCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get unifiedTaskListCancel;

  /// No description provided for @unifiedTaskListConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get unifiedTaskListConfirm;

  /// No description provided for @unifiedTaskListClearCompleted.
  ///
  /// In en, this message translates to:
  /// **'Clear completed tasks'**
  String get unifiedTaskListClearCompleted;

  /// No description provided for @unifiedTaskListClearFailed.
  ///
  /// In en, this message translates to:
  /// **'Clear failed tasks'**
  String get unifiedTaskListClearFailed;

  /// No description provided for @unifiedTaskListClearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear all tasks'**
  String get unifiedTaskListClearAll;

  /// No description provided for @unifiedTaskListRestoreInProgress.
  ///
  /// In en, this message translates to:
  /// **'Restoring task flow records…'**
  String get unifiedTaskListRestoreInProgress;

  /// No description provided for @unifiedTaskListRestoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read task flow records; task actions are paused'**
  String get unifiedTaskListRestoreFailed;

  /// No description provided for @unifiedTaskListClearIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Clear incomplete: {error}'**
  String unifiedTaskListClearIncomplete(String error);

  /// No description provided for @unifiedTaskListCancellationStillRunning.
  ///
  /// In en, this message translates to:
  /// **'The task flow is still running after cancellation.'**
  String get unifiedTaskListCancellationStillRunning;

  /// No description provided for @unifiedTaskListCancellationSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the task flow cancellation state. Please retry clearing.'**
  String get unifiedTaskListCancellationSaveFailed;

  /// No description provided for @unifiedTaskListRemovalSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save deletion of task flow records. Please retry clearing.'**
  String get unifiedTaskListRemovalSaveFailed;

  /// No description provided for @chatAutoContinuePrompt.
  ///
  /// In en, this message translates to:
  /// **'Continue if not finished.'**
  String get chatAutoContinuePrompt;

  /// No description provided for @chatSearchCurrent.
  ///
  /// In en, this message translates to:
  /// **'Search this conversation...'**
  String get chatSearchCurrent;

  /// No description provided for @chatSearchAll.
  ///
  /// In en, this message translates to:
  /// **'Search all conversations...'**
  String get chatSearchAll;

  /// No description provided for @searchPrevious.
  ///
  /// In en, this message translates to:
  /// **'Previous match'**
  String get searchPrevious;

  /// No description provided for @searchNext.
  ///
  /// In en, this message translates to:
  /// **'Next match'**
  String get searchNext;

  /// No description provided for @searchClose.
  ///
  /// In en, this message translates to:
  /// **'Close search'**
  String get searchClose;

  /// No description provided for @searchCurrentConversation.
  ///
  /// In en, this message translates to:
  /// **'Current conversation'**
  String get searchCurrentConversation;

  /// No description provided for @searchAllConversations.
  ///
  /// In en, this message translates to:
  /// **'All conversations'**
  String get searchAllConversations;

  /// No description provided for @chatReasoning.
  ///
  /// In en, this message translates to:
  /// **'Reasoning'**
  String get chatReasoning;

  /// No description provided for @chatTools.
  ///
  /// In en, this message translates to:
  /// **'Tools'**
  String get chatTools;

  /// No description provided for @chatCustomParameters.
  ///
  /// In en, this message translates to:
  /// **'Custom parameters'**
  String get chatCustomParameters;

  /// No description provided for @chatEditMessage.
  ///
  /// In en, this message translates to:
  /// **'Edit message'**
  String get chatEditMessage;

  /// No description provided for @actionClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get actionClose;

  /// No description provided for @chatEditWarning.
  ///
  /// In en, this message translates to:
  /// **'All messages below will be lost when you edit and resend'**
  String get chatEditWarning;

  /// No description provided for @chatAttachment.
  ///
  /// In en, this message translates to:
  /// **'Attachment'**
  String get chatAttachment;

  /// No description provided for @chatMessageHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a message...'**
  String get chatMessageHint;

  /// No description provided for @chatFullscreenEdit.
  ///
  /// In en, this message translates to:
  /// **'Full-screen editor'**
  String get chatFullscreenEdit;

  /// No description provided for @chatStopGeneration.
  ///
  /// In en, this message translates to:
  /// **'Stop generating'**
  String get chatStopGeneration;

  /// No description provided for @actionSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get actionSend;

  /// No description provided for @chatCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get chatCopy;

  /// No description provided for @actionSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get actionSave;

  /// No description provided for @actionRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get actionRetry;

  /// No description provided for @actionEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get actionEdit;

  /// No description provided for @chatViewResponseData.
  ///
  /// In en, this message translates to:
  /// **'View response data'**
  String get chatViewResponseData;

  /// No description provided for @chatViewRequestData.
  ///
  /// In en, this message translates to:
  /// **'View request data'**
  String get chatViewRequestData;

  /// No description provided for @chatInspectJson.
  ///
  /// In en, this message translates to:
  /// **'Inspect JSON'**
  String get chatInspectJson;

  /// No description provided for @chatConfirmEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit message'**
  String get chatConfirmEditTitle;

  /// No description provided for @chatConfirmEditDeleteFollowing.
  ///
  /// In en, this message translates to:
  /// **'Edit this message? This message and all following messages will be deleted.'**
  String get chatConfirmEditDeleteFollowing;

  /// No description provided for @chatConfirmResend.
  ///
  /// In en, this message translates to:
  /// **'Resend this message?'**
  String get chatConfirmResend;

  /// No description provided for @chatConfirmRetryTitle.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get chatConfirmRetryTitle;

  /// No description provided for @chatConfirmRetryDeleteFollowing.
  ///
  /// In en, this message translates to:
  /// **'Retry this response? This message and all following messages will be deleted.'**
  String get chatConfirmRetryDeleteFollowing;

  /// No description provided for @chatConfirmRegenerate.
  ///
  /// In en, this message translates to:
  /// **'Regenerate the response?'**
  String get chatConfirmRegenerate;

  /// No description provided for @chatDeleteMessageTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete message'**
  String get chatDeleteMessageTitle;

  /// No description provided for @chatDeleteMessageConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this message? This cannot be undone.'**
  String get chatDeleteMessageConfirm;

  /// No description provided for @chatThinking.
  ///
  /// In en, this message translates to:
  /// **'Thinking'**
  String get chatThinking;

  /// No description provided for @chatThinkingComplete.
  ///
  /// In en, this message translates to:
  /// **'Thought'**
  String get chatThinkingComplete;

  /// No description provided for @conversationDeleteOne.
  ///
  /// In en, this message translates to:
  /// **'Delete this conversation? This cannot be undone.'**
  String get conversationDeleteOne;

  /// Selected and total detected resource counts
  ///
  /// In en, this message translates to:
  /// **'{total, plural, one{Selected {selected}/{total} resource} other{Selected {selected}/{total} resources}}'**
  String mediaSelectionCount(int selected, int total);

  /// No description provided for @mediaSelectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Select media to download'**
  String get mediaSelectionTitle;

  /// Hide media playlist segments
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Hide {count} segment} other{Hide {count} segments}}'**
  String mediaCollapseSegments(int count);

  /// Show media playlist segments
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Show {count} segment} other{Show {count} segments}}'**
  String mediaExpandSegments(int count);

  /// No description provided for @mediaNoResources.
  ///
  /// In en, this message translates to:
  /// **'No resources detected'**
  String get mediaNoResources;

  /// No description provided for @mediaSegment.
  ///
  /// In en, this message translates to:
  /// **'Segment'**
  String get mediaSegment;

  /// No description provided for @mediaPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Playlist'**
  String get mediaPlaylist;

  /// No description provided for @mediaFullVideo.
  ///
  /// In en, this message translates to:
  /// **'Full video'**
  String get mediaFullVideo;

  /// Media duration with hours, minutes, and seconds
  ///
  /// In en, this message translates to:
  /// **'{hours} hr {minutes} min {seconds} sec'**
  String homeMediaDurationHoursMinutesSeconds(
    int hours,
    int minutes,
    int seconds,
  );

  /// Media duration display
  ///
  /// In en, this message translates to:
  /// **'Duration: {value}'**
  String mediaDuration(String value);

  /// Media dimensions display
  ///
  /// In en, this message translates to:
  /// **'Resolution: {width}x{height}'**
  String mediaResolution(int width, int height);

  /// No description provided for @mediaPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get mediaPreview;

  /// No description provided for @mediaSegmentPreviewHint.
  ///
  /// In en, this message translates to:
  /// **'Preview segments from the playlist'**
  String get mediaSegmentPreviewHint;

  /// Download selected resources
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Download {count} selected resource} other{Download {count} selected resources}}'**
  String mediaDownloadSelected(int count);

  /// No description provided for @mediaConfirmDownload.
  ///
  /// In en, this message translates to:
  /// **'Confirm download'**
  String get mediaConfirmDownload;

  /// No description provided for @chatNoMoreHistory.
  ///
  /// In en, this message translates to:
  /// **'No more messages'**
  String get chatNoMoreHistory;

  /// No description provided for @chatSendFailed.
  ///
  /// In en, this message translates to:
  /// **'Message failed to send'**
  String get chatSendFailed;

  /// No description provided for @chatViewErrorDetails.
  ///
  /// In en, this message translates to:
  /// **'View error details'**
  String get chatViewErrorDetails;

  /// No description provided for @chatCompactionCollapsed.
  ///
  /// In en, this message translates to:
  /// **'Context compacted · older messages summarized (click to collapse)'**
  String get chatCompactionCollapsed;

  /// No description provided for @chatCompactionExpanded.
  ///
  /// In en, this message translates to:
  /// **'Context compacted · older messages summarized (click to view summary)'**
  String get chatCompactionExpanded;

  /// No description provided for @chatEditConversationTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit conversation title'**
  String get chatEditConversationTitle;

  /// No description provided for @chatSearchMessages.
  ///
  /// In en, this message translates to:
  /// **'Search messages'**
  String get chatSearchMessages;

  /// No description provided for @chatApiMissingSettings.
  ///
  /// In en, this message translates to:
  /// **'⚠️ Chat API is not configured — go to Settings'**
  String get chatApiMissingSettings;

  /// No description provided for @appSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get appSettings;

  /// No description provided for @chatCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get chatCopied;

  /// No description provided for @chatNoSavableText.
  ///
  /// In en, this message translates to:
  /// **'There is no text to save'**
  String get chatNoSavableText;

  /// No description provided for @chatSaveMarkdownTitle.
  ///
  /// In en, this message translates to:
  /// **'Save message as Markdown'**
  String get chatSaveMarkdownTitle;

  /// No description provided for @chatSaveToolCallChoice.
  ///
  /// In en, this message translates to:
  /// **'This reply contains multiple tool calls. Choose what to save:'**
  String get chatSaveToolCallChoice;

  /// No description provided for @chatSaveCompleteMessage.
  ///
  /// In en, this message translates to:
  /// **'Save complete message'**
  String get chatSaveCompleteMessage;

  /// No description provided for @chatSaveLastMessage.
  ///
  /// In en, this message translates to:
  /// **'Save last message'**
  String get chatSaveLastMessage;

  /// No description provided for @chatSaveToAppFiles.
  ///
  /// In en, this message translates to:
  /// **'Save to app files'**
  String get chatSaveToAppFiles;

  /// No description provided for @chatSaveFolderHint.
  ///
  /// In en, this message translates to:
  /// **'Choose or create a folder for the .md file'**
  String get chatSaveFolderHint;

  /// No description provided for @chatSaveFilenameHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a file name (.md is added automatically)'**
  String get chatSaveFilenameHint;

  /// No description provided for @chatFilenameRequired.
  ///
  /// In en, this message translates to:
  /// **'The file name cannot be empty'**
  String get chatFilenameRequired;

  /// Path of the saved Markdown file
  ///
  /// In en, this message translates to:
  /// **'Saved to: {path}'**
  String chatSavedToPath(String path);

  /// Error from a failed save operation
  ///
  /// In en, this message translates to:
  /// **'Save failed: {error}'**
  String chatSaveFailed(String error);

  /// Path of the saved application file
  ///
  /// In en, this message translates to:
  /// **'Saved to app files: {path}'**
  String chatSavedToAppFiles(String path);

  /// No description provided for @chatSelectModel.
  ///
  /// In en, this message translates to:
  /// **'Select a model'**
  String get chatSelectModel;

  /// No description provided for @chatModelFallback.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get chatModelFallback;

  /// No description provided for @chatNoModelsAvailable.
  ///
  /// In en, this message translates to:
  /// **'No models available'**
  String get chatNoModelsAvailable;

  /// No description provided for @chatAvailableTools.
  ///
  /// In en, this message translates to:
  /// **'Available tools'**
  String get chatAvailableTools;

  /// No description provided for @chatNoToolsAvailable.
  ///
  /// In en, this message translates to:
  /// **'No tools available'**
  String get chatNoToolsAvailable;

  /// No description provided for @chatReasoningSettings.
  ///
  /// In en, this message translates to:
  /// **'Reasoning settings'**
  String get chatReasoningSettings;

  /// No description provided for @chatReasoningNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'No reasoning parameters are configured for this model. Add them in model settings.'**
  String get chatReasoningNotConfigured;

  /// No description provided for @chatReasoningEffort.
  ///
  /// In en, this message translates to:
  /// **'Reasoning effort'**
  String get chatReasoningEffort;

  /// No description provided for @chatReasoningEffortNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'No reasoning effort parameter is configured for this model. Add it in model settings.'**
  String get chatReasoningEffortNotConfigured;

  /// No description provided for @chatParameterNoOptions.
  ///
  /// In en, this message translates to:
  /// **'This parameter has no option values. Add them in model settings.'**
  String get chatParameterNoOptions;

  /// No description provided for @chatOtherReasoningNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'No other reasoning parameters are configured for this model.\nAdd them in model settings.'**
  String get chatOtherReasoningNotConfigured;

  /// No description provided for @chatCustomParamsNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'No custom parameters are configured for this model.\nAdd them in model settings.'**
  String get chatCustomParamsNotConfigured;

  /// No description provided for @chatNoOptionValues.
  ///
  /// In en, this message translates to:
  /// **'No option values. Add them in model settings.'**
  String get chatNoOptionValues;

  /// No description provided for @chatImageLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to load image'**
  String get chatImageLoadFailed;

  /// No description provided for @chatVideoLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to load video'**
  String get chatVideoLoadFailed;

  /// No description provided for @chatHtmlLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading HTML preview...'**
  String get chatHtmlLoading;

  /// No description provided for @chatPreviewLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Preview failed to load'**
  String get chatPreviewLoadFailed;

  /// No description provided for @albumPickerLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to load the app album'**
  String get albumPickerLoadFailed;

  /// No description provided for @chatHtmlPreview.
  ///
  /// In en, this message translates to:
  /// **'HTML preview'**
  String get chatHtmlPreview;

  /// No description provided for @chatMermaidLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading chart preview...'**
  String get chatMermaidLoading;

  /// No description provided for @chatMermaidPreview.
  ///
  /// In en, this message translates to:
  /// **'Mermaid preview'**
  String get chatMermaidPreview;

  /// No description provided for @chatZoomOut.
  ///
  /// In en, this message translates to:
  /// **'Zoom out'**
  String get chatZoomOut;

  /// No description provided for @chatZoomIn.
  ///
  /// In en, this message translates to:
  /// **'Zoom in'**
  String get chatZoomIn;

  /// No description provided for @chatJsonInspection.
  ///
  /// In en, this message translates to:
  /// **'JSON inspection'**
  String get chatJsonInspection;

  /// No description provided for @chatNoRequestData.
  ///
  /// In en, this message translates to:
  /// **'No request data'**
  String get chatNoRequestData;

  /// No description provided for @chatNoResponseData.
  ///
  /// In en, this message translates to:
  /// **'No response data'**
  String get chatNoResponseData;

  /// No description provided for @chatSaveMessage.
  ///
  /// In en, this message translates to:
  /// **'Save message'**
  String get chatSaveMessage;

  /// No description provided for @chatChooseSaveLocation.
  ///
  /// In en, this message translates to:
  /// **'Choose where to save the message'**
  String get chatChooseSaveLocation;

  /// No description provided for @chatChooseSaveLocationLabel.
  ///
  /// In en, this message translates to:
  /// **'Choose a save location:'**
  String get chatChooseSaveLocationLabel;

  /// No description provided for @chatSaveAppFile.
  ///
  /// In en, this message translates to:
  /// **'Save to app files'**
  String get chatSaveAppFile;

  /// No description provided for @chatSaveDevice.
  ///
  /// In en, this message translates to:
  /// **'Save to device'**
  String get chatSaveDevice;

  /// No description provided for @chatFileTypeAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio file'**
  String get chatFileTypeAudio;

  /// No description provided for @chatFileTypeVideo.
  ///
  /// In en, this message translates to:
  /// **'Video file'**
  String get chatFileTypeVideo;

  /// No description provided for @chatFileTypeDocument.
  ///
  /// In en, this message translates to:
  /// **'Document'**
  String get chatFileTypeDocument;

  /// No description provided for @chatFileTypeGeneric.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get chatFileTypeGeneric;

  /// No description provided for @chatInfoType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get chatInfoType;

  /// No description provided for @chatInfoSize.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get chatInfoSize;

  /// No description provided for @chatInfoPath.
  ///
  /// In en, this message translates to:
  /// **'Path'**
  String get chatInfoPath;

  /// No description provided for @chatErrorBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get chatErrorBack;

  /// No description provided for @chatErrorPrefix.
  ///
  /// In en, this message translates to:
  /// **'Error: '**
  String get chatErrorPrefix;

  /// No description provided for @chatErrorCancelled.
  ///
  /// In en, this message translates to:
  /// **'Output was interrupted by the user'**
  String get chatErrorCancelled;

  /// No description provided for @chatErrorProviderNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'Chat API is not configured. Open Settings to configure a provider.'**
  String get chatErrorProviderNotConfigured;

  /// No description provided for @chatErrorApiKeyNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'API key is not configured. Check Settings.'**
  String get chatErrorApiKeyNotConfigured;

  /// No description provided for @chatErrorServerConnection.
  ///
  /// In en, this message translates to:
  /// **'Unable to connect to the server. Check your network connection and API address.'**
  String get chatErrorServerConnection;

  /// No description provided for @chatErrorNetworkConnection.
  ///
  /// In en, this message translates to:
  /// **'Network connection failed. Check your network connection.'**
  String get chatErrorNetworkConnection;

  /// No description provided for @chatErrorTimeout.
  ///
  /// In en, this message translates to:
  /// **'Connection timed out. The server did not respond.'**
  String get chatErrorTimeout;

  /// Localized chat attachment feedback
  ///
  /// In en, this message translates to:
  /// **'Import failed: {error}'**
  String chatAttachmentImportFailed(String error);

  /// Localized chat attachment feedback
  ///
  /// In en, this message translates to:
  /// **'Could not take a photo: {error}'**
  String chatAttachmentCameraFailed(String error);

  /// Localized chat attachment feedback
  ///
  /// In en, this message translates to:
  /// **'{platform} does not support device gallery access: {error}'**
  String chatAttachmentGalleryUnsupportedPlatform(
    String platform,
    String error,
  );

  /// No description provided for @chatAttachmentWebPlatform.
  ///
  /// In en, this message translates to:
  /// **'Web browser'**
  String get chatAttachmentWebPlatform;

  /// No description provided for @chatAttachmentCurrentPlatform.
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get chatAttachmentCurrentPlatform;

  /// No description provided for @chatAttachmentGalleryPermissionHint.
  ///
  /// In en, this message translates to:
  /// **'Grant photo library access permission and try again.'**
  String get chatAttachmentGalleryPermissionHint;

  /// No description provided for @chatAttachmentBrowserPermissionHint.
  ///
  /// In en, this message translates to:
  /// **'Allow this website to access files in your browser settings.'**
  String get chatAttachmentBrowserPermissionHint;

  /// No description provided for @chatAttachmentGalleryFallbackHint.
  ///
  /// In en, this message translates to:
  /// **'Check that your device supports gallery selection.'**
  String get chatAttachmentGalleryFallbackHint;

  /// Localized chat attachment feedback
  ///
  /// In en, this message translates to:
  /// **'Could not import image: {error}\n{userHint}'**
  String chatAttachmentImageImportFailed(String error, String userHint);

  /// Localized chat attachment feedback
  ///
  /// In en, this message translates to:
  /// **'{platform} does not support file selection: {error}'**
  String chatAttachmentFileUnsupportedPlatform(String platform, String error);

  /// No description provided for @chatAttachmentFilePermissionHint.
  ///
  /// In en, this message translates to:
  /// **'Grant file access permission and try again.'**
  String get chatAttachmentFilePermissionHint;

  /// No description provided for @chatAttachmentFileFallbackHint.
  ///
  /// In en, this message translates to:
  /// **'Check that your device supports file selection.'**
  String get chatAttachmentFileFallbackHint;

  /// Localized chat attachment feedback
  ///
  /// In en, this message translates to:
  /// **'Could not import file: {error}\n{userHint}'**
  String chatAttachmentFileImportFailed(String error, String userHint);

  /// Localized chat attachment feedback
  ///
  /// In en, this message translates to:
  /// **'Imported {fileName}'**
  String chatAttachmentImported(String fileName);

  /// Localized chat attachment feedback
  ///
  /// In en, this message translates to:
  /// **'Could not save the edited image: {error}'**
  String chatAttachmentEditedImageSaveFailed(String error);

  /// No description provided for @chatDataDetails.
  ///
  /// In en, this message translates to:
  /// **'Data details'**
  String get chatDataDetails;

  /// No description provided for @chatErrorDetailOcrDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'OCR Diagnostics'**
  String get chatErrorDetailOcrDiagnostics;

  /// No description provided for @chatErrorDetailRequestUrl.
  ///
  /// In en, this message translates to:
  /// **'Request URL'**
  String get chatErrorDetailRequestUrl;

  /// No description provided for @chatErrorDetailRequestHeaders.
  ///
  /// In en, this message translates to:
  /// **'Request Headers'**
  String get chatErrorDetailRequestHeaders;

  /// No description provided for @chatErrorDetailRequestBody.
  ///
  /// In en, this message translates to:
  /// **'Request Body'**
  String get chatErrorDetailRequestBody;

  /// No description provided for @chatErrorDetailStatusCode.
  ///
  /// In en, this message translates to:
  /// **'Status Code'**
  String get chatErrorDetailStatusCode;

  /// No description provided for @chatErrorDetailResponseHeaders.
  ///
  /// In en, this message translates to:
  /// **'Response Headers'**
  String get chatErrorDetailResponseHeaders;

  /// No description provided for @chatErrorDetailResponseBody.
  ///
  /// In en, this message translates to:
  /// **'Response Body'**
  String get chatErrorDetailResponseBody;

  /// No description provided for @chatErrorDetailEmpty.
  ///
  /// In en, this message translates to:
  /// **'No detail data available'**
  String get chatErrorDetailEmpty;

  /// Clickable marker for omitted text in a Request Body preview
  ///
  /// In en, this message translates to:
  /// **'[middle content omitted, {count} characters]'**
  String chatErrorDetailOmittedContentMarker(int count);

  /// No description provided for @chatAudioPreviewClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get chatAudioPreviewClose;

  /// No description provided for @chatPreviewClose.
  ///
  /// In en, this message translates to:
  /// **'Close preview'**
  String get chatPreviewClose;

  /// No description provided for @actionBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get actionBack;

  /// No description provided for @chatCannotLoadFile.
  ///
  /// In en, this message translates to:
  /// **'Unable to load file'**
  String get chatCannotLoadFile;

  /// Label for a numbered reasoning section
  ///
  /// In en, this message translates to:
  /// **'Thinking {index}'**
  String chatThinkingNumbered(int index);

  /// No description provided for @taskFlowUiDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard unsaved changes?'**
  String get taskFlowUiDiscardTitle;

  /// No description provided for @taskFlowUiDiscardBody.
  ///
  /// In en, this message translates to:
  /// **'All unsaved changes will be lost if you go back.'**
  String get taskFlowUiDiscardBody;

  /// No description provided for @taskFlowUiContinueEditing.
  ///
  /// In en, this message translates to:
  /// **'Continue editing'**
  String get taskFlowUiContinueEditing;

  /// No description provided for @taskFlowUiDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get taskFlowUiDiscard;

  /// No description provided for @taskFlowUiUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get taskFlowUiUndo;

  /// No description provided for @taskFlowUiSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get taskFlowUiSave;

  /// No description provided for @taskFlowUiNameHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a task flow name'**
  String get taskFlowUiNameHint;

  /// No description provided for @taskFlowUiDescriptionHint.
  ///
  /// In en, this message translates to:
  /// **'Add a description (optional)'**
  String get taskFlowUiDescriptionHint;

  /// No description provided for @taskFlowUiNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a task flow name'**
  String get taskFlowUiNameRequired;

  /// No description provided for @taskFlowUiStepRequired.
  ///
  /// In en, this message translates to:
  /// **'Step {index}: {message}'**
  String taskFlowUiStepRequired(Object index, Object message);

  /// No description provided for @taskFlowUiParameterRequired.
  ///
  /// In en, this message translates to:
  /// **'“{parameter}” is required for “{block}”'**
  String taskFlowUiParameterRequired(Object block, Object parameter);

  /// No description provided for @taskFlowUiSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save. Your changes are still here. Try again.'**
  String get taskFlowUiSaveFailed;

  /// No description provided for @taskFlowUiRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get taskFlowUiRetry;

  /// No description provided for @taskFlowUiUpdated.
  ///
  /// In en, this message translates to:
  /// **'Task flow updated'**
  String get taskFlowUiUpdated;

  /// No description provided for @taskFlowUiCreated.
  ///
  /// In en, this message translates to:
  /// **'Task flow created'**
  String get taskFlowUiCreated;

  /// No description provided for @taskFlowUiTitle.
  ///
  /// In en, this message translates to:
  /// **'Task Flow'**
  String get taskFlowUiTitle;

  /// No description provided for @taskFlowUiNotFound.
  ///
  /// In en, this message translates to:
  /// **'Task not found'**
  String get taskFlowUiNotFound;

  /// No description provided for @taskFlowUiBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get taskFlowUiBack;

  /// No description provided for @taskFlowUiEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get taskFlowUiEdit;

  /// No description provided for @taskFlowUiInput.
  ///
  /// In en, this message translates to:
  /// **'Input ({label})'**
  String taskFlowUiInput(Object label);

  /// No description provided for @taskFlowUiInputHint.
  ///
  /// In en, this message translates to:
  /// **'Enter text or a link'**
  String get taskFlowUiInputHint;

  /// No description provided for @taskFlowUiProcessingSteps.
  ///
  /// In en, this message translates to:
  /// **'Processing steps'**
  String get taskFlowUiProcessingSteps;

  /// No description provided for @taskFlowUiStart.
  ///
  /// In en, this message translates to:
  /// **'Start task flow'**
  String get taskFlowUiStart;

  /// No description provided for @taskFlowUiNoInput.
  ///
  /// In en, this message translates to:
  /// **'No inputs yet. Tap below to add a web resource URL.'**
  String get taskFlowUiNoInput;

  /// No description provided for @taskFlowUiAddResource.
  ///
  /// In en, this message translates to:
  /// **'Add web resource'**
  String get taskFlowUiAddResource;

  /// No description provided for @taskFlowUiUrlHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a video or audio webpage URL'**
  String get taskFlowUiUrlHint;

  /// No description provided for @taskFlowUiDeleteInput.
  ///
  /// In en, this message translates to:
  /// **'Remove this input'**
  String get taskFlowUiDeleteInput;

  /// No description provided for @taskFlowUiHour.
  ///
  /// In en, this message translates to:
  /// **'hr'**
  String get taskFlowUiHour;

  /// No description provided for @taskFlowUiMinute.
  ///
  /// In en, this message translates to:
  /// **'min'**
  String get taskFlowUiMinute;

  /// No description provided for @taskFlowUiSecond.
  ///
  /// In en, this message translates to:
  /// **'sec'**
  String get taskFlowUiSecond;

  /// No description provided for @taskFlowUiPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview: '**
  String get taskFlowUiPreview;

  /// No description provided for @taskFlowUiDurationFormat.
  ///
  /// In en, this message translates to:
  /// **'hh:mm:ss'**
  String get taskFlowUiDurationFormat;

  /// No description provided for @taskFlowUiDurationHint.
  ///
  /// In en, this message translates to:
  /// **'Optional: filter video resources by duration. Leave blank to show all available resources.'**
  String get taskFlowUiDurationHint;

  /// No description provided for @taskFlowUiSelectImages.
  ///
  /// In en, this message translates to:
  /// **'Select images (multiple)'**
  String get taskFlowUiSelectImages;

  /// No description provided for @taskFlowUiSelectAudio.
  ///
  /// In en, this message translates to:
  /// **'Select audio (multiple)'**
  String get taskFlowUiSelectAudio;

  /// No description provided for @taskFlowUiSelectFiles.
  ///
  /// In en, this message translates to:
  /// **'Select files (multiple)'**
  String get taskFlowUiSelectFiles;

  /// No description provided for @taskFlowUiSelectVideo.
  ///
  /// In en, this message translates to:
  /// **'Select videos (multiple)'**
  String get taskFlowUiSelectVideo;

  /// No description provided for @taskFlowUiRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get taskFlowUiRemove;

  /// No description provided for @taskFlowUiRemovedFileCleanupFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not clean up the removed file: {error}'**
  String taskFlowUiRemovedFileCleanupFailed(Object error);

  /// No description provided for @taskFlowUiInitialInput.
  ///
  /// In en, this message translates to:
  /// **'0. Initial input'**
  String get taskFlowUiInitialInput;

  /// No description provided for @taskFlowUiInputType.
  ///
  /// In en, this message translates to:
  /// **'Input type: {type}'**
  String taskFlowUiInputType(Object type);

  /// No description provided for @taskFlowUiUserFlowInput.
  ///
  /// In en, this message translates to:
  /// **'Input provided when the user runs the task flow'**
  String get taskFlowUiUserFlowInput;

  /// No description provided for @taskFlowUiBlockInput.
  ///
  /// In en, this message translates to:
  /// **'Input: {type}'**
  String taskFlowUiBlockInput(Object type);

  /// No description provided for @taskFlowUiBlockOutput.
  ///
  /// In en, this message translates to:
  /// **'Output: {type}'**
  String taskFlowUiBlockOutput(Object type);

  /// No description provided for @taskFlowUiParameters.
  ///
  /// In en, this message translates to:
  /// **'Parameters:'**
  String get taskFlowUiParameters;

  /// No description provided for @taskFlowUiClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get taskFlowUiClose;

  /// No description provided for @taskFlowUiSelectAppImages.
  ///
  /// In en, this message translates to:
  /// **'Select images from the app (multiple)'**
  String get taskFlowUiSelectAppImages;

  /// No description provided for @taskFlowUiNoImages.
  ///
  /// In en, this message translates to:
  /// **'No images'**
  String get taskFlowUiNoImages;

  /// No description provided for @taskFlowUiSelectAppAudio.
  ///
  /// In en, this message translates to:
  /// **'Select audio from the app (multiple)'**
  String get taskFlowUiSelectAppAudio;

  /// No description provided for @taskFlowUiNoAudio.
  ///
  /// In en, this message translates to:
  /// **'No audio'**
  String get taskFlowUiNoAudio;

  /// No description provided for @taskFlowUiSelectAppVideo.
  ///
  /// In en, this message translates to:
  /// **'Select videos from the app (multiple)'**
  String get taskFlowUiSelectAppVideo;

  /// No description provided for @taskFlowUiNoVideo.
  ///
  /// In en, this message translates to:
  /// **'No videos'**
  String get taskFlowUiNoVideo;

  /// No description provided for @taskFlowUiFileSelectFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not select the file: {error}'**
  String taskFlowUiFileSelectFailed(Object error);

  /// No description provided for @taskFlowUiFileTooLarge.
  ///
  /// In en, this message translates to:
  /// **'“{name}” exceeds {limit} MB. Choose a smaller file.'**
  String taskFlowUiFileTooLarge(Object limit, Object name);

  /// No description provided for @taskFlowUiFileUnreadable.
  ///
  /// In en, this message translates to:
  /// **'“{name}” is empty or unreadable'**
  String taskFlowUiFileUnreadable(Object name);

  /// No description provided for @taskFlowUiSomeFilesMissing.
  ///
  /// In en, this message translates to:
  /// **'Some files are missing and were skipped'**
  String get taskFlowUiSomeFilesMissing;

  /// No description provided for @taskFlowUiSelectedFilesUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unable to access {count} selected file(s). Please select all files again.'**
  String taskFlowUiSelectedFilesUnavailable(int count);

  /// No description provided for @taskFlowUiQueuedOne.
  ///
  /// In en, this message translates to:
  /// **'Task flow added to the queue'**
  String get taskFlowUiQueuedOne;

  /// No description provided for @taskFlowUiQueuedMany.
  ///
  /// In en, this message translates to:
  /// **'Added {count} task flows to the queue'**
  String taskFlowUiQueuedMany(Object count);

  /// No description provided for @taskFlowUiRunTitle.
  ///
  /// In en, this message translates to:
  /// **'This Run'**
  String get taskFlowUiRunTitle;

  /// No description provided for @taskFlowUiCancelBatch.
  ///
  /// In en, this message translates to:
  /// **'Cancel entire batch'**
  String get taskFlowUiCancelBatch;

  /// No description provided for @taskFlowUiRestoringRecords.
  ///
  /// In en, this message translates to:
  /// **'Restoring task flow records…'**
  String get taskFlowUiRestoringRecords;

  /// No description provided for @taskFlowUiRecordsPaused.
  ///
  /// In en, this message translates to:
  /// **'Could not load task flow records. Task actions are paused.'**
  String get taskFlowUiRecordsPaused;

  /// No description provided for @taskFlowUiRecordsCleared.
  ///
  /// In en, this message translates to:
  /// **'Records for this run have been cleared'**
  String get taskFlowUiRecordsCleared;

  /// No description provided for @taskFlowUiRunsFinished.
  ///
  /// In en, this message translates to:
  /// **'{finished} of {total} runs finished'**
  String taskFlowUiRunsFinished(Object finished, Object total);

  /// No description provided for @taskFlowUiRecordsRemoved.
  ///
  /// In en, this message translates to:
  /// **' · {count} records cleared'**
  String taskFlowUiRecordsRemoved(Object count);

  /// No description provided for @taskFlowUiTemporaryFiles.
  ///
  /// In en, this message translates to:
  /// **'Temporary intermediate files'**
  String get taskFlowUiTemporaryFiles;

  /// No description provided for @taskFlowUiAddBlock.
  ///
  /// In en, this message translates to:
  /// **'Add block'**
  String get taskFlowUiAddBlock;

  /// No description provided for @taskFlowUiInsertBlockBefore.
  ///
  /// In en, this message translates to:
  /// **'Insert block before step {index}'**
  String taskFlowUiInsertBlockBefore(Object index);

  /// No description provided for @taskFlowUiIncompatibleAdjacentBlocks.
  ///
  /// In en, this message translates to:
  /// **'No block is compatible with both adjacent steps. Adjust the adjacent steps first.'**
  String get taskFlowUiIncompatibleAdjacentBlocks;

  /// No description provided for @taskFlowUiInsertBeforeStep.
  ///
  /// In en, this message translates to:
  /// **'Insert before step {index}'**
  String taskFlowUiInsertBeforeStep(Object index);

  /// No description provided for @taskFlowUiUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get taskFlowUiUnknown;

  /// No description provided for @taskFlowUiChooseBlock.
  ///
  /// In en, this message translates to:
  /// **'Choose a block'**
  String get taskFlowUiChooseBlock;

  /// No description provided for @taskFlowUiInsertBlock.
  ///
  /// In en, this message translates to:
  /// **'Insert block'**
  String get taskFlowUiInsertBlock;

  /// No description provided for @taskFlowUiPreviousOutput.
  ///
  /// In en, this message translates to:
  /// **'Previous step output'**
  String get taskFlowUiPreviousOutput;

  /// No description provided for @taskFlowUiNextStepNeeds.
  ///
  /// In en, this message translates to:
  /// **'; next step needs: {label}'**
  String taskFlowUiNextStepNeeds(Object label);

  /// No description provided for @taskFlowUiNoCompatibleBlock.
  ///
  /// In en, this message translates to:
  /// **'No block is compatible with the current type'**
  String get taskFlowUiNoCompatibleBlock;

  /// No description provided for @taskFlowUiReplaceBlock.
  ///
  /// In en, this message translates to:
  /// **'Replace block'**
  String get taskFlowUiReplaceBlock;

  /// No description provided for @taskFlowUiBlockCompatibility.
  ///
  /// In en, this message translates to:
  /// **'You can only replace this with a block that has compatible input and output types.'**
  String get taskFlowUiBlockCompatibility;

  /// No description provided for @taskFlowUiTemporaryCleanupTooltip.
  ///
  /// In en, this message translates to:
  /// **'Clean up after the next step saves its result successfully; the final step is always kept.'**
  String get taskFlowUiTemporaryCleanupTooltip;

  /// No description provided for @taskFlowUiSetParameters.
  ///
  /// In en, this message translates to:
  /// **'Set parameters'**
  String get taskFlowUiSetParameters;

  /// No description provided for @taskFlowUiReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get taskFlowUiReplace;

  /// No description provided for @taskFlowUiViewParameters.
  ///
  /// In en, this message translates to:
  /// **'Tap to view parameters'**
  String get taskFlowUiViewParameters;

  /// No description provided for @taskFlowUiTapSetParameters.
  ///
  /// In en, this message translates to:
  /// **'Tap to set parameters'**
  String get taskFlowUiTapSetParameters;

  /// No description provided for @taskFlowUiUnknownBlockType.
  ///
  /// In en, this message translates to:
  /// **'Unknown block: {name}'**
  String taskFlowUiUnknownBlockType(Object name);

  /// No description provided for @taskFlowUiBlockUnregistered.
  ///
  /// In en, this message translates to:
  /// **'This block type is not registered'**
  String get taskFlowUiBlockUnregistered;

  /// No description provided for @taskFlowUiStepActions.
  ///
  /// In en, this message translates to:
  /// **'Actions for step {index}'**
  String taskFlowUiStepActions(Object index);

  /// No description provided for @taskFlowUiInsertBefore.
  ///
  /// In en, this message translates to:
  /// **'Insert before'**
  String get taskFlowUiInsertBefore;

  /// No description provided for @taskFlowUiInsertAfter.
  ///
  /// In en, this message translates to:
  /// **'Insert after'**
  String get taskFlowUiInsertAfter;

  /// No description provided for @taskFlowUiCopyBlock.
  ///
  /// In en, this message translates to:
  /// **'Duplicate block'**
  String get taskFlowUiCopyBlock;

  /// No description provided for @taskFlowUiMoveUp.
  ///
  /// In en, this message translates to:
  /// **'Move up'**
  String get taskFlowUiMoveUp;

  /// No description provided for @taskFlowUiMoveUpDisabled.
  ///
  /// In en, this message translates to:
  /// **'Move up (already first)'**
  String get taskFlowUiMoveUpDisabled;

  /// No description provided for @taskFlowUiMoveDown.
  ///
  /// In en, this message translates to:
  /// **'Move down'**
  String get taskFlowUiMoveDown;

  /// No description provided for @taskFlowUiMoveDownDisabled.
  ///
  /// In en, this message translates to:
  /// **'Move down (already last)'**
  String get taskFlowUiMoveDownDisabled;

  /// No description provided for @taskFlowUiDeleteBlock.
  ///
  /// In en, this message translates to:
  /// **'Delete block'**
  String get taskFlowUiDeleteBlock;

  /// No description provided for @taskFlowUiInputLabel.
  ///
  /// In en, this message translates to:
  /// **'Input: {label}'**
  String taskFlowUiInputLabel(Object label);

  /// No description provided for @taskFlowUiOutputLabel.
  ///
  /// In en, this message translates to:
  /// **'Output: {label}'**
  String taskFlowUiOutputLabel(Object label);

  /// No description provided for @taskFlowUiUnregisteredBlockType.
  ///
  /// In en, this message translates to:
  /// **'Block type “{name}” is not registered'**
  String taskFlowUiUnregisteredBlockType(Object name);

  /// No description provided for @taskFlowUiBlockSettings.
  ///
  /// In en, this message translates to:
  /// **'{label} settings'**
  String taskFlowUiBlockSettings(Object label);

  /// No description provided for @taskFlowUiSendToAssistant.
  ///
  /// In en, this message translates to:
  /// **'The user message sent to the assistant is the previous step’s output'**
  String get taskFlowUiSendToAssistant;

  /// No description provided for @taskFlowUiTempSpaceInfo.
  ///
  /// In en, this message translates to:
  /// **'This step outputs to the flow’s temporary space. Its output is cleaned up after the next step saves successfully. The original save folder is preserved and restored when temporary mode is disabled.'**
  String get taskFlowUiTempSpaceInfo;

  /// No description provided for @taskFlowUiNoExtraParameters.
  ///
  /// In en, this message translates to:
  /// **'This block has no additional parameters'**
  String get taskFlowUiNoExtraParameters;

  /// No description provided for @taskFlowUiCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get taskFlowUiCancel;

  /// No description provided for @taskFlowUiConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get taskFlowUiConfirm;

  /// No description provided for @taskFlowUiConfigureModelFirst.
  ///
  /// In en, this message translates to:
  /// **'Configure a model first'**
  String get taskFlowUiConfigureModelFirst;

  /// No description provided for @taskFlowUiModelUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No model is selected or the model is unavailable. Select another model.'**
  String get taskFlowUiModelUnavailable;

  /// No description provided for @taskFlowUiModelIndexed.
  ///
  /// In en, this message translates to:
  /// **'Model {index}'**
  String taskFlowUiModelIndexed(Object index);

  /// No description provided for @taskFlowUiUnnamedProvider.
  ///
  /// In en, this message translates to:
  /// **'Unnamed provider'**
  String get taskFlowUiUnnamedProvider;

  /// No description provided for @taskFlowUiCustomModelParameters.
  ///
  /// In en, this message translates to:
  /// **'Custom model parameters'**
  String get taskFlowUiCustomModelParameters;

  /// No description provided for @taskFlowUiTtsVoiceMissing.
  ///
  /// In en, this message translates to:
  /// **'No TTS models have configured voices. You can enter an ID manually.'**
  String get taskFlowUiTtsVoiceMissing;

  /// No description provided for @taskFlowUiVoiceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Voice is unavailable. Select another voice.'**
  String get taskFlowUiVoiceUnavailable;

  /// No description provided for @taskFlowUiSelectVoice.
  ///
  /// In en, this message translates to:
  /// **'Select a voice'**
  String get taskFlowUiSelectVoice;

  /// No description provided for @taskFlowUiAssistantUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Assistant unavailable'**
  String get taskFlowUiAssistantUnavailable;

  /// No description provided for @taskFlowUiAssistantUseCurrent.
  ///
  /// In en, this message translates to:
  /// **'Not specified (use the currently selected assistant)'**
  String get taskFlowUiAssistantUseCurrent;

  /// No description provided for @taskFlowUiAssistantDeleted.
  ///
  /// In en, this message translates to:
  /// **'The configured assistant was deleted. Select another assistant.'**
  String get taskFlowUiAssistantDeleted;

  /// No description provided for @taskFlowUiChooseAssistant.
  ///
  /// In en, this message translates to:
  /// **'Choose an assistant'**
  String get taskFlowUiChooseAssistant;

  /// No description provided for @taskFlowUiOnlyCustomAssistants.
  ///
  /// In en, this message translates to:
  /// **'Only “My Assistants” can be selected (add one in “Chat → Assistants”)'**
  String get taskFlowUiOnlyCustomAssistants;

  /// No description provided for @taskFlowUiMyAssistants.
  ///
  /// In en, this message translates to:
  /// **'My Assistants'**
  String get taskFlowUiMyAssistants;

  /// No description provided for @taskFlowUiNoCustomAssistants.
  ///
  /// In en, this message translates to:
  /// **'No custom assistants yet. Create one in “Chat → Assistants”.'**
  String get taskFlowUiNoCustomAssistants;

  /// No description provided for @taskFlowUiYes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get taskFlowUiYes;

  /// No description provided for @taskFlowUiNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get taskFlowUiNo;

  /// No description provided for @taskFlowUiDefaultRoot.
  ///
  /// In en, this message translates to:
  /// **'Default (root folder)'**
  String get taskFlowUiDefaultRoot;

  /// No description provided for @taskFlowUiSelect.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get taskFlowUiSelect;

  /// No description provided for @taskFlowUiSelectSaveFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose a save folder'**
  String get taskFlowUiSelectSaveFolder;

  /// No description provided for @taskFlowUiCatCatchVideo.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get taskFlowUiCatCatchVideo;

  /// No description provided for @taskFlowUiCatCatchAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get taskFlowUiCatCatchAudio;

  /// No description provided for @taskFlowUiCatCatchEither.
  ///
  /// In en, this message translates to:
  /// **'Video or audio (filter based on downstream steps)'**
  String get taskFlowUiCatCatchEither;

  /// No description provided for @taskFlowUiManual.
  ///
  /// In en, this message translates to:
  /// **'Manual'**
  String get taskFlowUiManual;

  /// No description provided for @taskFlowUiAutomatic.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get taskFlowUiAutomatic;

  /// No description provided for @taskFlowUiAutomaticPrompt.
  ///
  /// In en, this message translates to:
  /// **'Automatic with confirmation'**
  String get taskFlowUiAutomaticPrompt;

  /// No description provided for @taskFlowUiEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Task Flow'**
  String get taskFlowUiEditTitle;

  /// No description provided for @taskFlowUiCreateTitle.
  ///
  /// In en, this message translates to:
  /// **'New Task Flow'**
  String get taskFlowUiCreateTitle;

  /// No description provided for @taskFlowUiStepNumber.
  ///
  /// In en, this message translates to:
  /// **'Step {index}: {message}'**
  String taskFlowUiStepNumber(Object index, Object message);

  /// No description provided for @taskFlowUiInputTypeValue.
  ///
  /// In en, this message translates to:
  /// **'Input type: {type}'**
  String taskFlowUiInputTypeValue(Object type);

  /// No description provided for @taskFlowUiBlockInputValue.
  ///
  /// In en, this message translates to:
  /// **'Input: {type}'**
  String taskFlowUiBlockInputValue(Object type);

  /// No description provided for @taskFlowUiBlockOutputValue.
  ///
  /// In en, this message translates to:
  /// **'Output: {type}'**
  String taskFlowUiBlockOutputValue(Object type);

  /// No description provided for @taskFlowUiCleanupError.
  ///
  /// In en, this message translates to:
  /// **'Could not clean up the removed file: {error}'**
  String taskFlowUiCleanupError(Object error);

  /// No description provided for @taskFlowUiSelectFileError.
  ///
  /// In en, this message translates to:
  /// **'Could not select the file: {error}'**
  String taskFlowUiSelectFileError(Object error);

  /// No description provided for @taskFlowUiLargeFile.
  ///
  /// In en, this message translates to:
  /// **'“{name}” exceeds {limit} MB. Choose a smaller file.'**
  String taskFlowUiLargeFile(Object limit, Object name);

  /// No description provided for @taskFlowUiUnreadableFile.
  ///
  /// In en, this message translates to:
  /// **'“{name}” is empty or unreadable'**
  String taskFlowUiUnreadableFile(Object name);

  /// No description provided for @taskFlowUiTemporary.
  ///
  /// In en, this message translates to:
  /// **'Temporary'**
  String get taskFlowUiTemporary;

  /// No description provided for @taskFlowUiTemporaryFileHint.
  ///
  /// In en, this message translates to:
  /// **'Temporary file (cleaned up after the next step succeeds)'**
  String get taskFlowUiTemporaryFileHint;

  /// No description provided for @taskFlowUiUnregisteredBlock.
  ///
  /// In en, this message translates to:
  /// **'Block type “{name}” is not registered'**
  String taskFlowUiUnregisteredBlock(Object name);

  /// No description provided for @taskFlowUiRunSummary.
  ///
  /// In en, this message translates to:
  /// **'{finished} of {total} runs finished'**
  String taskFlowUiRunSummary(Object finished, Object total);

  /// No description provided for @taskFlowUiClearedRecordCount.
  ///
  /// In en, this message translates to:
  /// **' · {count} records cleared'**
  String taskFlowUiClearedRecordCount(Object count);

  /// No description provided for @taskFlowUiInputOutput.
  ///
  /// In en, this message translates to:
  /// **'Input: {input} → Output: {output}'**
  String taskFlowUiInputOutput(Object input, Object output);

  /// No description provided for @unifiedTaskDownloadTag.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get unifiedTaskDownloadTag;

  /// No description provided for @unifiedTaskGroupTag.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get unifiedTaskGroupTag;

  /// No description provided for @unifiedTaskSynthesisTag.
  ///
  /// In en, this message translates to:
  /// **'Synthesis'**
  String get unifiedTaskSynthesisTag;

  /// No description provided for @unifiedTaskWaitingConfirmation.
  ///
  /// In en, this message translates to:
  /// **'Awaiting confirmation'**
  String get unifiedTaskWaitingConfirmation;

  /// No description provided for @unifiedTaskUnread.
  ///
  /// In en, this message translates to:
  /// **'Unread'**
  String get unifiedTaskUnread;

  /// No description provided for @taskFlowCardTag.
  ///
  /// In en, this message translates to:
  /// **'Task Flow'**
  String get taskFlowCardTag;

  /// No description provided for @taskFlowCardQueued.
  ///
  /// In en, this message translates to:
  /// **'Queued (waiting for resources)'**
  String get taskFlowCardQueued;

  /// No description provided for @taskFlowCardCompletedProgress.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} completed'**
  String taskFlowCardCompletedProgress(Object done, Object total);

  /// No description provided for @taskFlowCardCountLabel.
  ///
  /// In en, this message translates to:
  /// **'{count} {label}'**
  String taskFlowCardCountLabel(Object count, Object label);

  /// No description provided for @taskFlowCardFailedLabel.
  ///
  /// In en, this message translates to:
  /// **'failed'**
  String get taskFlowCardFailedLabel;

  /// No description provided for @taskFlowCardSkippedLabel.
  ///
  /// In en, this message translates to:
  /// **'skipped'**
  String get taskFlowCardSkippedLabel;

  /// No description provided for @taskFlowCardCancelledLabel.
  ///
  /// In en, this message translates to:
  /// **'cancelled'**
  String get taskFlowCardCancelledLabel;

  /// No description provided for @taskFlowCardInterruptedLabel.
  ///
  /// In en, this message translates to:
  /// **'interrupted'**
  String get taskFlowCardInterruptedLabel;

  /// No description provided for @taskFlowCardCancelFlow.
  ///
  /// In en, this message translates to:
  /// **'Cancel flow'**
  String get taskFlowCardCancelFlow;

  /// No description provided for @taskFlowCardRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get taskFlowCardRetry;

  /// No description provided for @taskFlowCardCancelBatch.
  ///
  /// In en, this message translates to:
  /// **'Cancel entire batch'**
  String get taskFlowCardCancelBatch;

  /// No description provided for @taskFlowCardDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get taskFlowCardDelete;

  /// No description provided for @taskFlowCardRetryFlow.
  ///
  /// In en, this message translates to:
  /// **'Retry task flow'**
  String get taskFlowCardRetryFlow;

  /// No description provided for @taskFlowCardNoSnapshot.
  ///
  /// In en, this message translates to:
  /// **'This run has no snapshot. It will start over using the current flow configuration.'**
  String get taskFlowCardNoSnapshot;

  /// No description provided for @taskFlowCardRetryInfo.
  ///
  /// In en, this message translates to:
  /// **'Starting over downloads files and calls models again. Retry with the configuration used at launch, or explicitly choose the latest configuration. To reuse completed steps, choose “Continue this execution.”'**
  String get taskFlowCardRetryInfo;

  /// No description provided for @taskFlowCardRunLatest.
  ///
  /// In en, this message translates to:
  /// **'Run with latest configuration'**
  String get taskFlowCardRunLatest;

  /// No description provided for @taskFlowCardRetryOriginal.
  ///
  /// In en, this message translates to:
  /// **'Retry with original configuration'**
  String get taskFlowCardRetryOriginal;

  /// No description provided for @taskFlowCardContinueExecution.
  ///
  /// In en, this message translates to:
  /// **'Continue this execution'**
  String get taskFlowCardContinueExecution;

  /// No description provided for @taskFlowCardRetryAsNew.
  ///
  /// In en, this message translates to:
  /// **'Run again'**
  String get taskFlowCardRetryAsNew;

  /// No description provided for @taskFlowCheckpointTitle.
  ///
  /// In en, this message translates to:
  /// **'Files and saved results'**
  String get taskFlowCheckpointTitle;

  /// No description provided for @taskFlowCheckpointLastSuccess.
  ///
  /// In en, this message translates to:
  /// **'Step result: {step}'**
  String taskFlowCheckpointLastSuccess(String step);

  /// No description provided for @taskFlowCheckpointInitialInput.
  ///
  /// In en, this message translates to:
  /// **'Starting input'**
  String get taskFlowCheckpointInitialInput;

  /// No description provided for @taskFlowCheckpointOutput.
  ///
  /// In en, this message translates to:
  /// **'saved output'**
  String get taskFlowCheckpointOutput;

  /// No description provided for @taskFlowCheckpointMappedStep.
  ///
  /// In en, this message translates to:
  /// **'Item outcomes for {step}'**
  String taskFlowCheckpointMappedStep(String step);

  /// No description provided for @taskFlowCheckpointItem.
  ///
  /// In en, this message translates to:
  /// **'Item {index} · {source}'**
  String taskFlowCheckpointItem(int index, String source);

  /// No description provided for @taskFlowCheckpointUnavailable.
  ///
  /// In en, this message translates to:
  /// **'{type} · unavailable'**
  String taskFlowCheckpointUnavailable(String type);

  /// No description provided for @taskFlowCheckpointMissingFile.
  ///
  /// In en, this message translates to:
  /// **'Saved file “{name}” is unavailable. You can retry as a new execution.'**
  String taskFlowCheckpointMissingFile(String name);

  /// No description provided for @taskFlowCheckpointUnknownFile.
  ///
  /// In en, this message translates to:
  /// **'file'**
  String get taskFlowCheckpointUnknownFile;

  /// No description provided for @taskFlowDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get taskFlowDetails;

  /// No description provided for @taskFlowDetailsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This task record is no longer available.'**
  String get taskFlowDetailsUnavailable;

  /// No description provided for @taskFlowDetailsProgress.
  ///
  /// In en, this message translates to:
  /// **'Steps and item results'**
  String get taskFlowDetailsProgress;

  /// No description provided for @taskFlowDetailsFiles.
  ///
  /// In en, this message translates to:
  /// **'Inputs and saved files'**
  String get taskFlowDetailsFiles;

  /// No description provided for @taskFlowTechnicalDetails.
  ///
  /// In en, this message translates to:
  /// **'Technical details'**
  String get taskFlowTechnicalDetails;

  /// No description provided for @taskFlowTechnicalIds.
  ///
  /// In en, this message translates to:
  /// **'Execution ID: {executionId}\nFlow ID: {flowId}'**
  String taskFlowTechnicalIds(String executionId, String flowId);

  /// No description provided for @taskFlowTechnicalStatus.
  ///
  /// In en, this message translates to:
  /// **'Status: {status}'**
  String taskFlowTechnicalStatus(String status);

  /// No description provided for @taskFlowDetailsCopied.
  ///
  /// In en, this message translates to:
  /// **'Safe details copied'**
  String get taskFlowDetailsCopied;

  /// No description provided for @taskFlowDetailsCopySafe.
  ///
  /// In en, this message translates to:
  /// **'Copy safe details'**
  String get taskFlowDetailsCopySafe;

  /// No description provided for @taskFlowCardDeleteRecord.
  ///
  /// In en, this message translates to:
  /// **'Delete task flow record'**
  String get taskFlowCardDeleteRecord;

  /// No description provided for @taskFlowCardDeleteBatchConfirm.
  ///
  /// In en, this message translates to:
  /// **'Deleting this run will cancel unfinished tasks in the batch and clear their subtask records. Delete?'**
  String get taskFlowCardDeleteBatchConfirm;

  /// No description provided for @taskFlowCardDeleteRunningConfirm.
  ///
  /// In en, this message translates to:
  /// **'This flow is running. Deleting it will cancel its active tasks. Delete?'**
  String get taskFlowCardDeleteRunningConfirm;

  /// No description provided for @taskFlowCardDeleteRecordConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this flow record and its subtask records?'**
  String get taskFlowCardDeleteRecordConfirm;

  /// No description provided for @taskFlowCardDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this flow record?'**
  String get taskFlowCardDeleteConfirm;

  /// No description provided for @taskFlowCardSaveCancelStateError.
  ///
  /// In en, this message translates to:
  /// **'Could not save the flow cancellation state. Try deleting again.'**
  String get taskFlowCardSaveCancelStateError;

  /// No description provided for @taskFlowCardStillRunning.
  ///
  /// In en, this message translates to:
  /// **'The flow is still running after cancellation.'**
  String get taskFlowCardStillRunning;

  /// No description provided for @taskFlowCardSaveDeleteStateError.
  ///
  /// In en, this message translates to:
  /// **'Could not save the flow record deletion state. Try deleting again.'**
  String get taskFlowCardSaveDeleteStateError;

  /// No description provided for @taskFlowCardConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get taskFlowCardConfirm;

  /// No description provided for @taskFlowCardWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting'**
  String get taskFlowCardWaiting;

  /// No description provided for @taskFlowCardRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get taskFlowCardRunning;

  /// No description provided for @taskFlowCardPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get taskFlowCardPaused;

  /// No description provided for @taskFlowCardCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get taskFlowCardCompleted;

  /// No description provided for @taskFlowCardFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get taskFlowCardFailed;

  /// No description provided for @taskFlowCardCanceled.
  ///
  /// In en, this message translates to:
  /// **'Canceled'**
  String get taskFlowCardCanceled;

  /// No description provided for @taskFlowCardInterrupted.
  ///
  /// In en, this message translates to:
  /// **'Interrupted'**
  String get taskFlowCardInterrupted;

  /// No description provided for @taskFlowCardSucceeded.
  ///
  /// In en, this message translates to:
  /// **'Skipped'**
  String get taskFlowCardSucceeded;

  /// No description provided for @taskFlowCardPause.
  ///
  /// In en, this message translates to:
  /// **'Pause flow'**
  String get taskFlowCardPause;

  /// No description provided for @taskFlowCardResume.
  ///
  /// In en, this message translates to:
  /// **'Resume flow'**
  String get taskFlowCardResume;

  /// No description provided for @taskFlowCardResumeInterrupted.
  ///
  /// In en, this message translates to:
  /// **'Resume from interrupted step'**
  String get taskFlowCardResumeInterrupted;

  /// No description provided for @taskFlowCardCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get taskFlowCardCancel;

  /// No description provided for @unifiedTaskType.
  ///
  /// In en, this message translates to:
  /// **'Task type'**
  String get unifiedTaskType;

  /// No description provided for @unifiedTaskCreatedAt.
  ///
  /// In en, this message translates to:
  /// **'Created'**
  String get unifiedTaskCreatedAt;

  /// No description provided for @unifiedTaskCompletedAt.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get unifiedTaskCompletedAt;

  /// No description provided for @unifiedTaskResultStatus.
  ///
  /// In en, this message translates to:
  /// **'Result status'**
  String get unifiedTaskResultStatus;

  /// No description provided for @unifiedTaskPartialResult.
  ///
  /// In en, this message translates to:
  /// **'Partial result; content may be incomplete'**
  String get unifiedTaskPartialResult;

  /// No description provided for @unifiedTaskErrorDetails.
  ///
  /// In en, this message translates to:
  /// **'Error details'**
  String get unifiedTaskErrorDetails;

  /// No description provided for @unifiedTaskViewErrorDetails.
  ///
  /// In en, this message translates to:
  /// **'View error details'**
  String get unifiedTaskViewErrorDetails;

  /// No description provided for @unifiedTaskOcrPerImage.
  ///
  /// In en, this message translates to:
  /// **'Recognize each image'**
  String get unifiedTaskOcrPerImage;

  /// No description provided for @unifiedTaskOcrPageIndex.
  ///
  /// In en, this message translates to:
  /// **'Image {index}'**
  String unifiedTaskOcrPageIndex(Object index);

  /// No description provided for @unifiedTaskOcrPending.
  ///
  /// In en, this message translates to:
  /// **'Waiting to recognize'**
  String get unifiedTaskOcrPending;

  /// No description provided for @unifiedTaskOcrRunning.
  ///
  /// In en, this message translates to:
  /// **'Recognizing'**
  String get unifiedTaskOcrRunning;

  /// No description provided for @unifiedTaskCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get unifiedTaskCompleted;

  /// No description provided for @unifiedTaskIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Incomplete result'**
  String get unifiedTaskIncomplete;

  /// No description provided for @unifiedTaskOcrFailed.
  ///
  /// In en, this message translates to:
  /// **'Recognition failed'**
  String get unifiedTaskOcrFailed;

  /// No description provided for @unifiedTaskCancelled.
  ///
  /// In en, this message translates to:
  /// **'Canceled'**
  String get unifiedTaskCancelled;

  /// No description provided for @unifiedTaskWaitingStart.
  ///
  /// In en, this message translates to:
  /// **'Waiting to start...'**
  String get unifiedTaskWaitingStart;

  /// No description provided for @unifiedTaskSteps.
  ///
  /// In en, this message translates to:
  /// **'Steps'**
  String get unifiedTaskSteps;

  /// No description provided for @unifiedTaskStartNow.
  ///
  /// In en, this message translates to:
  /// **'Start now'**
  String get unifiedTaskStartNow;

  /// No description provided for @unifiedTaskOpenFile.
  ///
  /// In en, this message translates to:
  /// **'Open file'**
  String get unifiedTaskOpenFile;

  /// No description provided for @unifiedTaskRetrySave.
  ///
  /// In en, this message translates to:
  /// **'Retry saving only'**
  String get unifiedTaskRetrySave;

  /// No description provided for @unifiedTaskRetryPartialSave.
  ///
  /// In en, this message translates to:
  /// **'Retry saving partial result only'**
  String get unifiedTaskRetryPartialSave;

  /// No description provided for @unifiedTaskSavePartialResult.
  ///
  /// In en, this message translates to:
  /// **'Save partial result'**
  String get unifiedTaskSavePartialResult;

  /// No description provided for @unifiedTaskRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get unifiedTaskRetry;

  /// No description provided for @unifiedTaskCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get unifiedTaskCancel;

  /// No description provided for @unifiedTaskDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get unifiedTaskDelete;

  /// No description provided for @unifiedTaskFormatUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Preview is not supported for this format'**
  String get unifiedTaskFormatUnsupported;

  /// No description provided for @unifiedTaskLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Load failed: {error}'**
  String unifiedTaskLoadFailed(Object error);

  /// No description provided for @unifiedTaskPlaybackFailed.
  ///
  /// In en, this message translates to:
  /// **'Playback failed: {error}'**
  String unifiedTaskPlaybackFailed(Object error);

  /// No description provided for @unifiedTaskAudioFile.
  ///
  /// In en, this message translates to:
  /// **'Audio file'**
  String get unifiedTaskAudioFile;

  /// No description provided for @unifiedTaskPreviewLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load preview'**
  String get unifiedTaskPreviewLoadFailed;

  /// No description provided for @unifiedTaskUnknownSize.
  ///
  /// In en, this message translates to:
  /// **'Unknown size'**
  String get unifiedTaskUnknownSize;

  /// No description provided for @unifiedTaskUnnamedRecording.
  ///
  /// In en, this message translates to:
  /// **'Untitled recording'**
  String get unifiedTaskUnnamedRecording;

  /// No description provided for @unifiedTaskPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get unifiedTaskPause;

  /// No description provided for @unifiedTaskClearTask.
  ///
  /// In en, this message translates to:
  /// **'Clear task'**
  String get unifiedTaskClearTask;

  /// No description provided for @unifiedTaskContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get unifiedTaskContinue;

  /// No description provided for @unifiedTaskRemoveFromList.
  ///
  /// In en, this message translates to:
  /// **'Remove from list'**
  String get unifiedTaskRemoveFromList;

  /// No description provided for @unifiedTaskSynthesisText.
  ///
  /// In en, this message translates to:
  /// **'Synthesized text'**
  String get unifiedTaskSynthesisText;

  /// No description provided for @unifiedTaskViewFullSynthesisText.
  ///
  /// In en, this message translates to:
  /// **'View full synthesized text'**
  String get unifiedTaskViewFullSynthesisText;

  /// No description provided for @unifiedTaskStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get unifiedTaskStatus;

  /// No description provided for @unifiedTaskDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get unifiedTaskDetails;

  /// No description provided for @unifiedTaskSynthesisError.
  ///
  /// In en, this message translates to:
  /// **'Synthesis error details'**
  String get unifiedTaskSynthesisError;

  /// No description provided for @unifiedTaskClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get unifiedTaskClose;

  /// No description provided for @unifiedTaskRawRequestResponse.
  ///
  /// In en, this message translates to:
  /// **'Raw request and response'**
  String get unifiedTaskRawRequestResponse;

  /// No description provided for @unifiedTaskRawRequestBody.
  ///
  /// In en, this message translates to:
  /// **'Raw request body:'**
  String get unifiedTaskRawRequestBody;

  /// No description provided for @unifiedTaskRawResponseBody.
  ///
  /// In en, this message translates to:
  /// **'Raw response body:'**
  String get unifiedTaskRawResponseBody;

  /// No description provided for @commonJustNow.
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get commonJustNow;

  /// No description provided for @commonMinutesAgo.
  ///
  /// In en, this message translates to:
  /// **'{count} min ago'**
  String commonMinutesAgo(Object count);

  /// No description provided for @commonHoursAgo.
  ///
  /// In en, this message translates to:
  /// **'{count} hr ago'**
  String commonHoursAgo(Object count);

  /// No description provided for @unifiedDurationSeconds.
  ///
  /// In en, this message translates to:
  /// **'{seconds} sec'**
  String unifiedDurationSeconds(Object seconds);

  /// No description provided for @unifiedDurationMinutesSeconds.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min {seconds} sec'**
  String unifiedDurationMinutesSeconds(Object minutes, Object seconds);

  /// No description provided for @unifiedDurationHoursMinutes.
  ///
  /// In en, this message translates to:
  /// **'{hours} hr {minutes} min'**
  String unifiedDurationHoursMinutes(Object hours, Object minutes);

  /// No description provided for @unifiedTaskTypeOcr.
  ///
  /// In en, this message translates to:
  /// **'Image text recognition'**
  String get unifiedTaskTypeOcr;

  /// No description provided for @unifiedTaskTypeAsr.
  ///
  /// In en, this message translates to:
  /// **'Audio transcription'**
  String get unifiedTaskTypeAsr;

  /// No description provided for @unifiedTaskTypeAudioSeparation.
  ///
  /// In en, this message translates to:
  /// **'Audio separation'**
  String get unifiedTaskTypeAudioSeparation;

  /// No description provided for @backgroundTaskGeneratedOcrTitle.
  ///
  /// In en, this message translates to:
  /// **'OCR: {basename}'**
  String backgroundTaskGeneratedOcrTitle(Object basename);

  /// No description provided for @backgroundTaskGeneratedAudioSeparationTitle.
  ///
  /// In en, this message translates to:
  /// **'Audio separation: {basename}'**
  String backgroundTaskGeneratedAudioSeparationTitle(Object basename);

  /// No description provided for @unifiedTaskTypeChat.
  ///
  /// In en, this message translates to:
  /// **'Assistant chat'**
  String get unifiedTaskTypeChat;

  /// No description provided for @unifiedTaskPlayAudio.
  ///
  /// In en, this message translates to:
  /// **'Play audio'**
  String get unifiedTaskPlayAudio;

  /// No description provided for @unifiedTaskPauseAudio.
  ///
  /// In en, this message translates to:
  /// **'Pause audio'**
  String get unifiedTaskPauseAudio;

  /// No description provided for @catcatchFlowActionNotStarted.
  ///
  /// In en, this message translates to:
  /// **'Flow action did not start. Check the flow status and try again.'**
  String get catcatchFlowActionNotStarted;

  /// No description provided for @catcatchFlowActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Flow action failed: {error}'**
  String catcatchFlowActionFailed(Object error);

  /// No description provided for @catcatchWebViewRecoveryGuidance.
  ///
  /// In en, this message translates to:
  /// **'Automatic page scanning timed out. Sign in or configure a user script on this page; after media is detected, choose Continue flow.'**
  String get catcatchWebViewRecoveryGuidance;

  /// No description provided for @browserRecoveryContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue flow'**
  String get browserRecoveryContinue;

  /// No description provided for @catcatchSkipped.
  ///
  /// In en, this message translates to:
  /// **'Skipped (nothing to process)'**
  String get catcatchSkipped;

  /// No description provided for @catCatchDetailMediaResources.
  ///
  /// In en, this message translates to:
  /// **'Found {count} media resources'**
  String catCatchDetailMediaResources(Object count);

  /// No description provided for @catCatchDetailResources.
  ///
  /// In en, this message translates to:
  /// **'Found {count} resources'**
  String catCatchDetailResources(Object count);

  /// No description provided for @catCatchDetailBrowserResources.
  ///
  /// In en, this message translates to:
  /// **'Browser found {count} resources'**
  String catCatchDetailBrowserResources(Object count);

  /// No description provided for @catCatchDetailPlaylistResources.
  ///
  /// In en, this message translates to:
  /// **'Found {total} resources ({segments} playlist segments)'**
  String catCatchDetailPlaylistResources(Object total, Object segments);

  /// No description provided for @catCatchDetailChooseResource.
  ///
  /// In en, this message translates to:
  /// **'{count} resources found. Choose one.'**
  String catCatchDetailChooseResource(Object count);

  /// No description provided for @catCatchDetailAutoSelectFirst.
  ///
  /// In en, this message translates to:
  /// **'Automatically selected result 1 and started downloading'**
  String get catCatchDetailAutoSelectFirst;

  /// No description provided for @catCatchDetailAutoSelectRemaining.
  ///
  /// In en, this message translates to:
  /// **'1 result remains; started downloading automatically'**
  String get catCatchDetailAutoSelectRemaining;

  /// No description provided for @catCatchDetailSkipFormat.
  ///
  /// In en, this message translates to:
  /// **'Conversion skipped for .{extension}; this format needs no conversion'**
  String catCatchDetailSkipFormat(Object extension);

  /// No description provided for @catCatchDetailSkipNoExtension.
  ///
  /// In en, this message translates to:
  /// **'Conversion skipped; this format needs no conversion'**
  String get catCatchDetailSkipNoExtension;

  /// No description provided for @catCatchDetailDurationFiltered.
  ///
  /// In en, this message translates to:
  /// **'After filtering for {duration}, {remaining} results remain ({removed} unmatched resources excluded)'**
  String catCatchDetailDurationFiltered(
    Object duration,
    Object remaining,
    Object removed,
  );

  /// No description provided for @catCatchDetailDurationAllMatch.
  ///
  /// In en, this message translates to:
  /// **'All {count} resources match the {duration} duration filter'**
  String catCatchDetailDurationAllMatch(Object count, Object duration);

  /// No description provided for @catCatchDurationHours.
  ///
  /// In en, this message translates to:
  /// **'{count}h'**
  String catCatchDurationHours(Object count);

  /// No description provided for @catCatchDurationMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count}m'**
  String catCatchDurationMinutes(Object count);

  /// No description provided for @catCatchDurationSeconds.
  ///
  /// In en, this message translates to:
  /// **'{count}s'**
  String catCatchDurationSeconds(Object count);

  /// No description provided for @catcatchRetryStep.
  ///
  /// In en, this message translates to:
  /// **'Retry this step'**
  String get catcatchRetryStep;

  /// No description provided for @catcatchCollapseSegments.
  ///
  /// In en, this message translates to:
  /// **'Hide {count} segments'**
  String catcatchCollapseSegments(Object count);

  /// No description provided for @catcatchShowSegments.
  ///
  /// In en, this message translates to:
  /// **'Show {count} segments'**
  String catcatchShowSegments(Object count);

  /// No description provided for @catcatchSelectedResources.
  ///
  /// In en, this message translates to:
  /// **'{selected} of {total} resources selected'**
  String catcatchSelectedResources(Object selected, Object total);

  /// No description provided for @catcatchDetectedMediaResources.
  ///
  /// In en, this message translates to:
  /// **'{count} media resources detected'**
  String catcatchDetectedMediaResources(Object count);

  /// No description provided for @catcatchFlowSelectOrCombine.
  ///
  /// In en, this message translates to:
  /// **'(select one resource or combine an audio/video pair)'**
  String get catcatchFlowSelectOrCombine;

  /// No description provided for @catcatchSelectMultiple.
  ///
  /// In en, this message translates to:
  /// **'(tap to select; multiple allowed)'**
  String get catcatchSelectMultiple;

  /// No description provided for @catcatchWaitingForResources.
  ///
  /// In en, this message translates to:
  /// **'Waiting for flow resources'**
  String get catcatchWaitingForResources;

  /// No description provided for @catcatchDownloadSelected.
  ///
  /// In en, this message translates to:
  /// **'Download {count} selected resources'**
  String catcatchDownloadSelected(Object count);

  /// No description provided for @catcatchSelectResources.
  ///
  /// In en, this message translates to:
  /// **'Select resources'**
  String get catcatchSelectResources;

  /// No description provided for @catcatchPossibleSplit.
  ///
  /// In en, this message translates to:
  /// **'⚠ Possible separate audio and video streams'**
  String get catcatchPossibleSplit;

  /// No description provided for @catcatchSplitExplanation.
  ///
  /// In en, this message translates to:
  /// **'These resources may be separate audio and video streams for the same video. You can combine them or download only one stream.'**
  String get catcatchSplitExplanation;

  /// No description provided for @catcatchAudioStream.
  ///
  /// In en, this message translates to:
  /// **'🎵 Audio stream'**
  String get catcatchAudioStream;

  /// No description provided for @catcatchVideoStream.
  ///
  /// In en, this message translates to:
  /// **'🎬 Video stream'**
  String get catcatchVideoStream;

  /// No description provided for @catcatchMergeAudioVideo.
  ///
  /// In en, this message translates to:
  /// **'Combine audio and video'**
  String get catcatchMergeAudioVideo;

  /// No description provided for @catcatchVideoOnly.
  ///
  /// In en, this message translates to:
  /// **'Video only'**
  String get catcatchVideoOnly;

  /// No description provided for @catcatchAudioOnly.
  ///
  /// In en, this message translates to:
  /// **'Audio only'**
  String get catcatchAudioOnly;

  /// No description provided for @catcatchSegmentsPlaylistPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview segments using the playlist'**
  String get catcatchSegmentsPlaylistPreview;

  /// No description provided for @catcatchPreviewAudio.
  ///
  /// In en, this message translates to:
  /// **'Preview audio'**
  String get catcatchPreviewAudio;

  /// No description provided for @catcatchPreviewVideo.
  ///
  /// In en, this message translates to:
  /// **'Preview video'**
  String get catcatchPreviewVideo;

  /// No description provided for @catcatchDuration.
  ///
  /// In en, this message translates to:
  /// **'Duration: {duration}'**
  String catcatchDuration(Object duration);

  /// No description provided for @catcatchSegment.
  ///
  /// In en, this message translates to:
  /// **'Segment'**
  String get catcatchSegment;

  /// No description provided for @catcatchPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Playlist'**
  String get catcatchPlaylist;

  /// No description provided for @catcatchFullVideo.
  ///
  /// In en, this message translates to:
  /// **'Full video'**
  String get catcatchFullVideo;

  /// No description provided for @catcatchSeparateTracks.
  ///
  /// In en, this message translates to:
  /// **'Separate tracks'**
  String get catcatchSeparateTracks;

  /// No description provided for @catcatchPreviewPlaylistOnly.
  ///
  /// In en, this message translates to:
  /// **'Preview using the playlist'**
  String get catcatchPreviewPlaylistOnly;

  /// No description provided for @catcatchPreviewUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Preview is not supported'**
  String get catcatchPreviewUnsupported;

  /// No description provided for @catcatchUnknownFormat.
  ///
  /// In en, this message translates to:
  /// **'Unknown format'**
  String get catcatchUnknownFormat;

  /// No description provided for @catcatchNeedPlaylistProcessing.
  ///
  /// In en, this message translates to:
  /// **'Playlist processing required'**
  String get catcatchNeedPlaylistProcessing;

  /// No description provided for @catcatchSpecialFormatDetected.
  ///
  /// In en, this message translates to:
  /// **'Special format detected'**
  String get catcatchSpecialFormatDetected;

  /// No description provided for @catcatchPlaylistInfo.
  ///
  /// In en, this message translates to:
  /// **'This resource is a playlist ({format}). It must be parsed and all segments downloaded and combined into a playable video.'**
  String catcatchPlaylistInfo(Object format);

  /// No description provided for @catcatchFormatInfo.
  ///
  /// In en, this message translates to:
  /// **'The downloaded file is in {format}, not standard MP4. The built-in pure Dart remux engine will convert it to MP4 (TS/FLV/EV1 require no external dependencies).'**
  String catcatchFormatInfo(Object format);

  /// No description provided for @catcatchContinueBeforeConfirm.
  ///
  /// In en, this message translates to:
  /// **'Resume the flow before confirming format handling'**
  String get catcatchContinueBeforeConfirm;

  /// No description provided for @catcatchAutoProcess.
  ///
  /// In en, this message translates to:
  /// **'Process automatically'**
  String get catcatchAutoProcess;

  /// No description provided for @catcatchKeepOriginalFormat.
  ///
  /// In en, this message translates to:
  /// **'Keep original format'**
  String get catcatchKeepOriginalFormat;

  /// No description provided for @catcatchResumeSupported.
  ///
  /// In en, this message translates to:
  /// **'Resume supported'**
  String get catcatchResumeSupported;

  /// No description provided for @catcatchResumeUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This site does not support resuming'**
  String get catcatchResumeUnsupported;

  /// No description provided for @catcatchPauseDownload.
  ///
  /// In en, this message translates to:
  /// **'Pause download'**
  String get catcatchPauseDownload;

  /// No description provided for @catcatchResumeDownload.
  ///
  /// In en, this message translates to:
  /// **'Resume download'**
  String get catcatchResumeDownload;

  /// No description provided for @catcatchRestartDownload.
  ///
  /// In en, this message translates to:
  /// **'Download again'**
  String get catcatchRestartDownload;

  /// No description provided for @catcatchPendingFormatAction.
  ///
  /// In en, this message translates to:
  /// **'Waiting for flow resources'**
  String get catcatchPendingFormatAction;

  /// No description provided for @quitDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Quit app?'**
  String get quitDialogTitle;

  /// No description provided for @quitDialogRunningTasks.
  ///
  /// In en, this message translates to:
  /// **'{count} tasks are running. Quitting will interrupt them. Do you want to quit?'**
  String quitDialogRunningTasks(Object count);

  /// No description provided for @quitDialogNoTasks.
  ///
  /// In en, this message translates to:
  /// **'Do you want to quit Stroom?'**
  String get quitDialogNoTasks;

  /// No description provided for @quitDialogCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get quitDialogCancel;

  /// No description provided for @quitDialogExit.
  ///
  /// In en, this message translates to:
  /// **'Quit'**
  String get quitDialogExit;

  /// No description provided for @searchPanelNewConversation.
  ///
  /// In en, this message translates to:
  /// **'New conversation'**
  String get searchPanelNewConversation;

  /// No description provided for @searchPanelTitle.
  ///
  /// In en, this message translates to:
  /// **'Search conversations'**
  String get searchPanelTitle;

  /// No description provided for @searchPanelHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a keyword...'**
  String get searchPanelHint;

  /// No description provided for @searchPanelByTitle.
  ///
  /// In en, this message translates to:
  /// **'Search titles'**
  String get searchPanelByTitle;

  /// No description provided for @searchPanelByContent.
  ///
  /// In en, this message translates to:
  /// **'Search content'**
  String get searchPanelByContent;

  /// No description provided for @searchPanelResults.
  ///
  /// In en, this message translates to:
  /// **'{count} results'**
  String searchPanelResults(Object count);

  /// No description provided for @searchPanelPrompt.
  ///
  /// In en, this message translates to:
  /// **'Enter a keyword to search'**
  String get searchPanelPrompt;

  /// No description provided for @searchPanelNoResults.
  ///
  /// In en, this message translates to:
  /// **'No matching conversations found'**
  String get searchPanelNoResults;

  /// No description provided for @topicItemNew.
  ///
  /// In en, this message translates to:
  /// **'New topic'**
  String get topicItemNew;

  /// No description provided for @topicItemUnpin.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get topicItemUnpin;

  /// No description provided for @topicItemPin.
  ///
  /// In en, this message translates to:
  /// **'Pin'**
  String get topicItemPin;

  /// No description provided for @topicItemMarkUnread.
  ///
  /// In en, this message translates to:
  /// **'Mark as unread'**
  String get topicItemMarkUnread;

  /// No description provided for @topicItemMarkRead.
  ///
  /// In en, this message translates to:
  /// **'Mark as read'**
  String get topicItemMarkRead;

  /// No description provided for @topicItemRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get topicItemRename;

  /// No description provided for @topicItemAutoName.
  ///
  /// In en, this message translates to:
  /// **'Auto name'**
  String get topicItemAutoName;

  /// No description provided for @topicItemDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get topicItemDelete;

  /// No description provided for @galleryChoiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose an image source'**
  String get galleryChoiceTitle;

  /// No description provided for @galleryChoiceDevice.
  ///
  /// In en, this message translates to:
  /// **'Device gallery'**
  String get galleryChoiceDevice;

  /// No description provided for @galleryChoiceDeviceDescription.
  ///
  /// In en, this message translates to:
  /// **'Browse photos and videos on your device'**
  String get galleryChoiceDeviceDescription;

  /// No description provided for @galleryChoiceApp.
  ///
  /// In en, this message translates to:
  /// **'App gallery'**
  String get galleryChoiceApp;

  /// No description provided for @galleryChoiceAppDescription.
  ///
  /// In en, this message translates to:
  /// **'Choose from the app gallery'**
  String get galleryChoiceAppDescription;

  /// No description provided for @appMediaUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Could not read file'**
  String get appMediaUnreadable;

  /// No description provided for @appMediaLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load files: {error}'**
  String appMediaLoadError(Object error);

  /// No description provided for @appMediaClearSelection.
  ///
  /// In en, this message translates to:
  /// **'Clear ({count})'**
  String appMediaClearSelection(Object count);

  /// No description provided for @appMediaConfirmSelectionCount.
  ///
  /// In en, this message translates to:
  /// **'Done ({count})'**
  String appMediaConfirmSelectionCount(Object count);

  /// No description provided for @appMediaConfirmSelection.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get appMediaConfirmSelection;

  /// No description provided for @appMediaEmptyFolder.
  ///
  /// In en, this message translates to:
  /// **'This folder is empty'**
  String get appMediaEmptyFolder;

  /// No description provided for @appMediaRoot.
  ///
  /// In en, this message translates to:
  /// **'Go to root folder'**
  String get appMediaRoot;

  /// No description provided for @appMediaParentFolder.
  ///
  /// In en, this message translates to:
  /// **'Back: {name}'**
  String appMediaParentFolder(Object name);

  /// No description provided for @appMediaSelectedFiles.
  ///
  /// In en, this message translates to:
  /// **'{count} files selected'**
  String appMediaSelectedFiles(Object count);

  /// No description provided for @chatAlbumPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'App album'**
  String get chatAlbumPickerTitle;

  /// No description provided for @chatAlbumPickerEmpty.
  ///
  /// In en, this message translates to:
  /// **'No images available'**
  String get chatAlbumPickerEmpty;

  /// No description provided for @appAlbumPickerSelectedImages.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} image selected} other{{count} images selected}}'**
  String appAlbumPickerSelectedImages(num count);

  /// No description provided for @chatFilePickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose files'**
  String get chatFilePickerTitle;

  /// No description provided for @chatFilePickerTabText.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get chatFilePickerTabText;

  /// No description provided for @chatFilePickerTabImages.
  ///
  /// In en, this message translates to:
  /// **'Images'**
  String get chatFilePickerTabImages;

  /// No description provided for @chatFilePickerTabVideos.
  ///
  /// In en, this message translates to:
  /// **'Videos'**
  String get chatFilePickerTabVideos;

  /// No description provided for @chatFilePickerTabAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get chatFilePickerTabAudio;

  /// No description provided for @chatFilePickerEmpty.
  ///
  /// In en, this message translates to:
  /// **'No files available'**
  String get chatFilePickerEmpty;

  /// No description provided for @chatFilePickerLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load files'**
  String get chatFilePickerLoadFailed;

  /// No description provided for @chatVideoPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose app videos'**
  String get chatVideoPickerTitle;

  /// No description provided for @chatVideoPickerEmpty.
  ///
  /// In en, this message translates to:
  /// **'No videos available'**
  String get chatVideoPickerEmpty;

  /// No description provided for @imagePreviewCrop.
  ///
  /// In en, this message translates to:
  /// **'Crop'**
  String get imagePreviewCrop;

  /// No description provided for @imagePreviewEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get imagePreviewEdit;

  /// No description provided for @imagePreviewLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load image'**
  String get imagePreviewLoadFailed;

  /// No description provided for @runningElapsed.
  ///
  /// In en, this message translates to:
  /// **'Running for {elapsed}'**
  String runningElapsed(Object elapsed);

  /// No description provided for @chatAttachmentFile.
  ///
  /// In en, this message translates to:
  /// **'Attach file'**
  String get chatAttachmentFile;

  /// No description provided for @chatAttachmentCamera.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get chatAttachmentCamera;

  /// No description provided for @chatAttachmentDeviceGallery.
  ///
  /// In en, this message translates to:
  /// **'Device gallery'**
  String get chatAttachmentDeviceGallery;

  /// No description provided for @chatAttachmentDeviceFiles.
  ///
  /// In en, this message translates to:
  /// **'Device files'**
  String get chatAttachmentDeviceFiles;

  /// No description provided for @chatAttachmentAppFiles.
  ///
  /// In en, this message translates to:
  /// **'App files'**
  String get chatAttachmentAppFiles;

  /// No description provided for @fileManagerTodayTime.
  ///
  /// In en, this message translates to:
  /// **'Today {time}'**
  String fileManagerTodayTime(Object time);

  /// No description provided for @fileManagerYesterdayTime.
  ///
  /// In en, this message translates to:
  /// **'Yesterday {time}'**
  String fileManagerYesterdayTime(Object time);

  /// No description provided for @fileManagerDaysAgoTime.
  ///
  /// In en, this message translates to:
  /// **'{days} days ago {time}'**
  String fileManagerDaysAgoTime(Object days, Object time);

  /// No description provided for @markdownGenerating.
  ///
  /// In en, this message translates to:
  /// **'Generating...'**
  String get markdownGenerating;

  /// No description provided for @htmlPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get htmlPreview;

  /// No description provided for @htmlReturnToCard.
  ///
  /// In en, this message translates to:
  /// **'Return to card'**
  String get htmlReturnToCard;

  /// No description provided for @htmlGenerating.
  ///
  /// In en, this message translates to:
  /// **'Generating...'**
  String get htmlGenerating;

  /// No description provided for @htmlFullscreen.
  ///
  /// In en, this message translates to:
  /// **'View fullscreen'**
  String get htmlFullscreen;

  /// No description provided for @htmlViewCode.
  ///
  /// In en, this message translates to:
  /// **'View code'**
  String get htmlViewCode;

  /// No description provided for @codeScrollToBottom.
  ///
  /// In en, this message translates to:
  /// **'Scroll to bottom'**
  String get codeScrollToBottom;

  /// No description provided for @codeSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get codeSave;

  /// No description provided for @codeDisableWrap.
  ///
  /// In en, this message translates to:
  /// **'Disable wrapping'**
  String get codeDisableWrap;

  /// No description provided for @codeEnableWrap.
  ///
  /// In en, this message translates to:
  /// **'Wrap lines'**
  String get codeEnableWrap;

  /// No description provided for @codeCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'Copy failed: {error}'**
  String codeCopyFailed(Object error);

  /// No description provided for @codeCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get codeCopied;

  /// No description provided for @codeCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get codeCopy;

  /// No description provided for @codeEmptySave.
  ///
  /// In en, this message translates to:
  /// **'Code is empty and cannot be saved'**
  String get codeEmptySave;

  /// No description provided for @codeSaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Save code'**
  String get codeSaveTitle;

  /// No description provided for @codeSavedTo.
  ///
  /// In en, this message translates to:
  /// **'Saved to: {path}'**
  String codeSavedTo(Object path);

  /// No description provided for @codeSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Save failed: {error}'**
  String codeSaveFailed(Object error);

  /// No description provided for @fileManagerCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get fileManagerCopy;

  /// No description provided for @fileManagerMove.
  ///
  /// In en, this message translates to:
  /// **'Move'**
  String get fileManagerMove;

  /// No description provided for @fileManagerRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get fileManagerRename;

  /// No description provided for @fileManagerExport.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get fileManagerExport;

  /// No description provided for @fileManagerDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get fileManagerDelete;

  /// No description provided for @fileManagerAncestorFolders.
  ///
  /// In en, this message translates to:
  /// **'Ancestor folders'**
  String get fileManagerAncestorFolders;

  /// No description provided for @fileManagerRoot.
  ///
  /// In en, this message translates to:
  /// **'Root'**
  String get fileManagerRoot;

  /// No description provided for @fileManagerSelectedItems.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String fileManagerSelectedItems(Object count);

  /// No description provided for @fileManagerSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get fileManagerSelectAll;

  /// No description provided for @fileManagerRenameUndo.
  ///
  /// In en, this message translates to:
  /// **'Last batch rename result and undo'**
  String get fileManagerRenameUndo;

  /// No description provided for @fileManagerSortBy.
  ///
  /// In en, this message translates to:
  /// **'Sort ({field})'**
  String fileManagerSortBy(Object field);

  /// No description provided for @fileManagerSortCreated.
  ///
  /// In en, this message translates to:
  /// **'Sort by created date'**
  String get fileManagerSortCreated;

  /// No description provided for @fileManagerSortModified.
  ///
  /// In en, this message translates to:
  /// **'Sort by modified date'**
  String get fileManagerSortModified;

  /// No description provided for @fileManagerSortName.
  ///
  /// In en, this message translates to:
  /// **'Sort by name'**
  String get fileManagerSortName;

  /// No description provided for @fileManagerSortSize.
  ///
  /// In en, this message translates to:
  /// **'Sort by size'**
  String get fileManagerSortSize;

  /// No description provided for @fileManagerListView.
  ///
  /// In en, this message translates to:
  /// **'List view'**
  String get fileManagerListView;

  /// No description provided for @fileManagerThumbnailView.
  ///
  /// In en, this message translates to:
  /// **'Thumbnail view'**
  String get fileManagerThumbnailView;

  /// No description provided for @fileManagerCreateFolder.
  ///
  /// In en, this message translates to:
  /// **'Create folder'**
  String get fileManagerCreateFolder;

  /// No description provided for @fileManagerRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh list'**
  String get fileManagerRefresh;

  /// No description provided for @fileManagerEmptyFolder.
  ///
  /// In en, this message translates to:
  /// **'This folder is empty'**
  String get fileManagerEmptyFolder;

  /// No description provided for @fileManagerNoFiles.
  ///
  /// In en, this message translates to:
  /// **'No files'**
  String get fileManagerNoFiles;

  /// No description provided for @fileManagerBackRoot.
  ///
  /// In en, this message translates to:
  /// **'Back to root'**
  String get fileManagerBackRoot;

  /// No description provided for @fileManagerBackFolder.
  ///
  /// In en, this message translates to:
  /// **'Back: {name}'**
  String fileManagerBackFolder(Object name);

  /// No description provided for @fileManagerMultiSelect.
  ///
  /// In en, this message translates to:
  /// **'Select multiple'**
  String get fileManagerMultiSelect;

  /// No description provided for @fileManagerOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get fileManagerOpen;

  /// No description provided for @fileManagerPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get fileManagerPreview;

  /// No description provided for @fileManagerFolderAndFilesCount.
  ///
  /// In en, this message translates to:
  /// **'{files} files, {folders} subfolders'**
  String fileManagerFolderAndFilesCount(Object files, Object folders);

  /// No description provided for @fileManagerSubfoldersCount.
  ///
  /// In en, this message translates to:
  /// **'{count} subfolders'**
  String fileManagerSubfoldersCount(Object count);

  /// No description provided for @fileManagerFilesCount.
  ///
  /// In en, this message translates to:
  /// **'{count} files'**
  String fileManagerFilesCount(Object count);

  /// No description provided for @fileManagerEmptyFolderLabel.
  ///
  /// In en, this message translates to:
  /// **'Empty folder'**
  String get fileManagerEmptyFolderLabel;

  /// No description provided for @fileManagerFileExists.
  ///
  /// In en, this message translates to:
  /// **'File “{name}.{format}” already exists'**
  String fileManagerFileExists(Object format, Object name);

  /// No description provided for @fileManagerRenameFailed.
  ///
  /// In en, this message translates to:
  /// **'Rename failed: {error}'**
  String fileManagerRenameFailed(Object error);

  /// No description provided for @fileManagerChooseTargetFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose a destination folder'**
  String get fileManagerChooseTargetFolder;

  /// No description provided for @fileManagerAlreadyAtDestination.
  ///
  /// In en, this message translates to:
  /// **'The file is already at the destination'**
  String get fileManagerAlreadyAtDestination;

  /// No description provided for @fileManagerMoveNameConflict.
  ///
  /// In en, this message translates to:
  /// **'A file with the same name already exists in the destination. Move canceled.'**
  String get fileManagerMoveNameConflict;

  /// No description provided for @fileManagerMoveFailed.
  ///
  /// In en, this message translates to:
  /// **'Move failed: {error}'**
  String fileManagerMoveFailed(Object error);

  /// No description provided for @fileManagerChooseCopyDestination.
  ///
  /// In en, this message translates to:
  /// **'Choose a folder to copy to'**
  String get fileManagerChooseCopyDestination;

  /// No description provided for @fileManagerCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'Copy failed: {error}'**
  String fileManagerCopyFailed(Object error);

  /// No description provided for @fileManagerDeleteConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm deletion'**
  String get fileManagerDeleteConfirmTitle;

  /// No description provided for @fileManagerDeleteFileConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this file? This action cannot be undone.'**
  String get fileManagerDeleteFileConfirm;

  /// No description provided for @fileManagerCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get fileManagerCancel;

  /// No description provided for @fileManagerDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Delete failed: {error}'**
  String fileManagerDeleteFailed(Object error);

  /// No description provided for @fileManagerFolderAlreadyThere.
  ///
  /// In en, this message translates to:
  /// **'The folder is already at the destination. Operation canceled.'**
  String get fileManagerFolderAlreadyThere;

  /// No description provided for @fileManagerFolderConflict.
  ///
  /// In en, this message translates to:
  /// **'A folder with the same name exists at the destination, or the destination is inside the selected folder. Operation canceled.'**
  String get fileManagerFolderConflict;

  /// No description provided for @fileManagerBatchDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm bulk deletion'**
  String get fileManagerBatchDeleteTitle;

  /// No description provided for @fileManagerDeleteSelectedConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete the {count} selected items? This action cannot be undone.'**
  String fileManagerDeleteSelectedConfirm(Object count);

  /// No description provided for @fileManagerBatchDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Bulk delete failed: {error}'**
  String fileManagerBatchDeleteFailed(Object error);

  /// No description provided for @fileManagerExportConflict.
  ///
  /// In en, this message translates to:
  /// **'Export paths for the selected files and folders conflict'**
  String get fileManagerExportConflict;

  /// No description provided for @fileManagerSelectedAlreadyThere.
  ///
  /// In en, this message translates to:
  /// **'The selected file is already at the destination. Move canceled.'**
  String get fileManagerSelectedAlreadyThere;

  /// No description provided for @fileManagerBatchMoveFailed.
  ///
  /// In en, this message translates to:
  /// **'Bulk move failed: {error}'**
  String fileManagerBatchMoveFailed(Object error);

  /// No description provided for @fileManagerCopyConflict.
  ///
  /// In en, this message translates to:
  /// **'The selection contains files with duplicate names. Copy canceled; copy them one at a time.'**
  String get fileManagerCopyConflict;

  /// No description provided for @fileManagerBatchCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'Bulk copy failed: {error}'**
  String fileManagerBatchCopyFailed(Object error);

  /// No description provided for @fileManagerClosedError.
  ///
  /// In en, this message translates to:
  /// **'The file page is closed'**
  String get fileManagerClosedError;

  /// No description provided for @fileManagerBatchRenameFailed.
  ///
  /// In en, this message translates to:
  /// **'Bulk rename failed: {error}'**
  String fileManagerBatchRenameFailed(Object error);

  /// No description provided for @fileManagerFolderNameHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a folder name'**
  String get fileManagerFolderNameHint;

  /// No description provided for @fileManagerCreate.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get fileManagerCreate;

  /// No description provided for @fileManagerFolderExists.
  ///
  /// In en, this message translates to:
  /// **'Folder already exists'**
  String get fileManagerFolderExists;

  /// No description provided for @fileManagerCreateFolderFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not create folder: {error}'**
  String fileManagerCreateFolderFailed(Object error);

  /// No description provided for @fileManagerFolderCreated.
  ///
  /// In en, this message translates to:
  /// **'Folder “{name}” created'**
  String fileManagerFolderCreated(Object name);

  /// No description provided for @fileManagerRenameFolderTitle.
  ///
  /// In en, this message translates to:
  /// **'Rename folder'**
  String get fileManagerRenameFolderTitle;

  /// No description provided for @fileManagerNewNameHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a new name'**
  String get fileManagerNewNameHint;

  /// No description provided for @fileManagerTargetFolderConflict.
  ///
  /// In en, this message translates to:
  /// **'A folder with the same name already exists at the destination. Operation canceled.'**
  String get fileManagerTargetFolderConflict;

  /// No description provided for @fileManagerMoveFolderTitle.
  ///
  /// In en, this message translates to:
  /// **'Move folder to…'**
  String get fileManagerMoveFolderTitle;

  /// No description provided for @fileManagerCopyFolderTitle.
  ///
  /// In en, this message translates to:
  /// **'Copy folder to…'**
  String get fileManagerCopyFolderTitle;

  /// No description provided for @fileManagerFolderSelfConflict.
  ///
  /// In en, this message translates to:
  /// **'A folder with the same name exists at the destination, or the destination is the folder itself. Operation canceled.'**
  String get fileManagerFolderSelfConflict;

  /// No description provided for @fileManagerDeleteFolderConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete folder “{name}”? Its {count} files will also be deleted.'**
  String fileManagerDeleteFolderConfirm(Object count, Object name);

  /// No description provided for @fileManagerDeleteEmptyFolderConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete empty folder “{name}”?'**
  String fileManagerDeleteEmptyFolderConfirm(Object name);

  /// No description provided for @fileManagerDeleteFolderTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm folder deletion'**
  String get fileManagerDeleteFolderTitle;

  /// No description provided for @fileManagerRefreshFailed.
  ///
  /// In en, this message translates to:
  /// **'Refresh failed: {error}'**
  String fileManagerRefreshFailed(Object error);

  /// No description provided for @fileManagerRefreshed.
  ///
  /// In en, this message translates to:
  /// **'File list refreshed'**
  String get fileManagerRefreshed;

  /// No description provided for @fileManagerRenameFileTitle.
  ///
  /// In en, this message translates to:
  /// **'Rename file'**
  String get fileManagerRenameFileTitle;

  /// No description provided for @fileManagerFormat.
  ///
  /// In en, this message translates to:
  /// **'Format'**
  String get fileManagerFormat;

  /// No description provided for @fileManagerFolderAtDestination.
  ///
  /// In en, this message translates to:
  /// **'Folder is already at the destination'**
  String get fileManagerFolderAtDestination;

  /// No description provided for @folderPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose folder'**
  String get folderPickerTitle;

  /// No description provided for @folderPickerExists.
  ///
  /// In en, this message translates to:
  /// **'Folder already exists'**
  String get folderPickerExists;

  /// No description provided for @folderPickerCreateFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not create folder: {error}'**
  String folderPickerCreateFailed(Object error);

  /// No description provided for @folderPickerRefreshFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not refresh folder list: {error}'**
  String folderPickerRefreshFailed(Object error);

  /// No description provided for @folderPickerInstruction.
  ///
  /// In en, this message translates to:
  /// **'Click to select; double-click to open a folder'**
  String get folderPickerInstruction;

  /// No description provided for @folderPickerFileName.
  ///
  /// In en, this message translates to:
  /// **'File name'**
  String get folderPickerFileName;

  /// No description provided for @folderPickerFileNameHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a file name'**
  String get folderPickerFileNameHint;

  /// No description provided for @folderPickerBack.
  ///
  /// In en, this message translates to:
  /// **'Go up one level'**
  String get folderPickerBack;

  /// No description provided for @folderPickerPath.
  ///
  /// In en, this message translates to:
  /// **'Root > {path}'**
  String folderPickerPath(Object path);

  /// No description provided for @folderPickerRoot.
  ///
  /// In en, this message translates to:
  /// **'Root'**
  String get folderPickerRoot;

  /// No description provided for @folderPickerCurrentFolder.
  ///
  /// In en, this message translates to:
  /// **'Current folder'**
  String get folderPickerCurrentFolder;

  /// No description provided for @folderPickerSubfolders.
  ///
  /// In en, this message translates to:
  /// **'Subfolders'**
  String get folderPickerSubfolders;

  /// No description provided for @folderPickerNoFolders.
  ///
  /// In en, this message translates to:
  /// **'No folders'**
  String get folderPickerNoFolders;

  /// No description provided for @folderPickerExistingFolders.
  ///
  /// In en, this message translates to:
  /// **'Existing folders'**
  String get folderPickerExistingFolders;

  /// No description provided for @folderPickerCreateNew.
  ///
  /// In en, this message translates to:
  /// **'Create new folder'**
  String get folderPickerCreateNew;

  /// No description provided for @folderPickerFolderNameHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a folder name'**
  String get folderPickerFolderNameHint;

  /// No description provided for @folderPickerCancelCreate.
  ///
  /// In en, this message translates to:
  /// **'Cancel creation'**
  String get folderPickerCancelCreate;

  /// No description provided for @folderPickerCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get folderPickerCancel;

  /// No description provided for @folderPickerConfirm.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get folderPickerConfirm;

  /// No description provided for @batchRunReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read file list: {error}'**
  String batchRunReadFailed(Object error);

  /// No description provided for @batchRunPreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing…'**
  String get batchRunPreparing;

  /// No description provided for @batchRunUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get batchRunUndo;

  /// No description provided for @batchRunRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get batchRunRename;

  /// No description provided for @batchRunFailedAction.
  ///
  /// In en, this message translates to:
  /// **'Could not {label}'**
  String batchRunFailedAction(Object label);

  /// No description provided for @batchRunCompletedCount.
  ///
  /// In en, this message translates to:
  /// **'{label} {count} items'**
  String batchRunCompletedCount(Object count, Object label);

  /// No description provided for @batchRunSummary.
  ///
  /// In en, this message translates to:
  /// **'{label}: {completed} succeeded, {failed} failed, {remaining} remaining'**
  String batchRunSummary(
    Object completed,
    Object failed,
    Object label,
    Object remaining,
  );

  /// No description provided for @batchRunFailedItem.
  ///
  /// In en, this message translates to:
  /// **'Failed: {id} → {name}'**
  String batchRunFailedItem(Object id, Object name);

  /// No description provided for @batchRunReportCopied.
  ///
  /// In en, this message translates to:
  /// **'Execution report copied'**
  String get batchRunReportCopied;

  /// No description provided for @batchRunCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'Copy failed. Try again.'**
  String get batchRunCopyFailed;

  /// No description provided for @batchRunWorking.
  ///
  /// In en, this message translates to:
  /// **'{label}…'**
  String batchRunWorking(Object label);

  /// No description provided for @batchRunTitle.
  ///
  /// In en, this message translates to:
  /// **'Batch rename results'**
  String get batchRunTitle;

  /// No description provided for @batchRunStoppedRetain.
  ///
  /// In en, this message translates to:
  /// **'Stopping keeps completed items. You can undo them on the results page.'**
  String get batchRunStoppedRetain;

  /// No description provided for @batchRunFailedRemaining.
  ///
  /// In en, this message translates to:
  /// **'Failed; remaining items were not processed'**
  String get batchRunFailedRemaining;

  /// No description provided for @batchRunUndoInfo.
  ///
  /// In en, this message translates to:
  /// **'Undo restores the original names for items completed in this run. Undo is refused if the file list has changed since.'**
  String get batchRunUndoInfo;

  /// No description provided for @batchRunUncertain.
  ///
  /// In en, this message translates to:
  /// **'Some item states could not be confirmed. Check the file list; automatic undo is unavailable to avoid overwriting files.'**
  String get batchRunUncertain;

  /// No description provided for @batchRunUndoing.
  ///
  /// In en, this message translates to:
  /// **'Restoring original names…'**
  String get batchRunUndoing;

  /// No description provided for @batchRunStopping.
  ///
  /// In en, this message translates to:
  /// **'Stopping…'**
  String get batchRunStopping;

  /// No description provided for @batchRunStopRemaining.
  ///
  /// In en, this message translates to:
  /// **'Stop remaining items'**
  String get batchRunStopRemaining;

  /// No description provided for @batchRunCopyReport.
  ///
  /// In en, this message translates to:
  /// **'Copy report'**
  String get batchRunCopyReport;

  /// No description provided for @batchRunUndoRemaining.
  ///
  /// In en, this message translates to:
  /// **'Continue undoing the remaining {count}'**
  String batchRunUndoRemaining(Object count);

  /// No description provided for @batchRunUndoCompleted.
  ///
  /// In en, this message translates to:
  /// **'Undo completed renames'**
  String get batchRunUndoCompleted;

  /// No description provided for @batchRunDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get batchRunDone;

  /// No description provided for @codeEditorTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit parameter value'**
  String get codeEditorTitle;

  /// No description provided for @codeEditorFormat.
  ///
  /// In en, this message translates to:
  /// **'Format'**
  String get codeEditorFormat;

  /// No description provided for @codeEditorCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get codeEditorCancel;

  /// No description provided for @codeEditorConfirm.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get codeEditorConfirm;

  /// No description provided for @codeEditorInvalidJson.
  ///
  /// In en, this message translates to:
  /// **'Invalid JSON. Fix it before saving.'**
  String get codeEditorInvalidJson;

  /// No description provided for @codeEditorParamPath.
  ///
  /// In en, this message translates to:
  /// **'Parameter name path (expanded into nested JSON when sent)'**
  String get codeEditorParamPath;

  /// No description provided for @codeEditorErrorPosition.
  ///
  /// In en, this message translates to:
  /// **'Line {line}, column {column}: {message}'**
  String codeEditorErrorPosition(String line, String column, String message);

  /// No description provided for @codeEditorJsonError.
  ///
  /// In en, this message translates to:
  /// **'JSON format error: {message}'**
  String codeEditorJsonError(String message);

  /// No description provided for @codeEditorInvalidFormat.
  ///
  /// In en, this message translates to:
  /// **'Invalid JSON format'**
  String get codeEditorInvalidFormat;

  /// No description provided for @toolCallCompacted.
  ///
  /// In en, this message translates to:
  /// **'Compacted'**
  String get toolCallCompacted;

  /// No description provided for @mermaidSaveEmpty.
  ///
  /// In en, this message translates to:
  /// **'Mermaid code is empty. Nothing to save.'**
  String get mermaidSaveEmpty;

  /// No description provided for @mermaidFolderLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load folders: {error}'**
  String mermaidFolderLoadFailed(String error);

  /// No description provided for @mermaidSaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Save Mermaid diagram'**
  String get mermaidSaveTitle;

  /// No description provided for @mermaidSaveHint.
  ///
  /// In en, this message translates to:
  /// **'Choose or create a folder for the .mmd file'**
  String get mermaidSaveHint;

  /// No description provided for @mermaidSaveFilenameHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a file name (.mmd is added automatically)'**
  String get mermaidSaveFilenameHint;

  /// No description provided for @mermaidFilenameEmpty.
  ///
  /// In en, this message translates to:
  /// **'File name cannot be empty'**
  String get mermaidFilenameEmpty;

  /// No description provided for @mermaidSaveSuccess.
  ///
  /// In en, this message translates to:
  /// **'Saved to text storage: {folder}/{name}.mmd'**
  String mermaidSaveSuccess(String folder, String name);

  /// No description provided for @mermaidSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Save failed: {error}'**
  String mermaidSaveFailed(String error);

  /// No description provided for @mermaidPrepareEngine.
  ///
  /// In en, this message translates to:
  /// **'Preparing rendering engine...'**
  String get mermaidPrepareEngine;

  /// No description provided for @mermaidRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get mermaidRetry;

  /// No description provided for @batchRuleEmpty.
  ///
  /// In en, this message translates to:
  /// **'Cannot be empty'**
  String get batchRuleEmpty;

  /// No description provided for @batchRuleNumber.
  ///
  /// In en, this message translates to:
  /// **'Enter a number'**
  String get batchRuleNumber;

  /// No description provided for @batchRulePositive.
  ///
  /// In en, this message translates to:
  /// **'Enter a number greater than 0'**
  String get batchRulePositive;

  /// No description provided for @batchRuleMin.
  ///
  /// In en, this message translates to:
  /// **'Must be at least {min}'**
  String batchRuleMin(String min);

  /// No description provided for @batchRuleMax.
  ///
  /// In en, this message translates to:
  /// **'Must be no greater than {max}'**
  String batchRuleMax(String max);

  /// No description provided for @batchRulePrefix.
  ///
  /// In en, this message translates to:
  /// **'Prefix'**
  String get batchRulePrefix;

  /// No description provided for @batchRuleSuffix.
  ///
  /// In en, this message translates to:
  /// **'Suffix'**
  String get batchRuleSuffix;

  /// No description provided for @batchRuleStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get batchRuleStart;

  /// No description provided for @batchRuleStep.
  ///
  /// In en, this message translates to:
  /// **'Step'**
  String get batchRuleStep;

  /// No description provided for @batchRuleDigits.
  ///
  /// In en, this message translates to:
  /// **'Digits'**
  String get batchRuleDigits;

  /// No description provided for @batchRuleSeparator.
  ///
  /// In en, this message translates to:
  /// **'Separator'**
  String get batchRuleSeparator;

  /// No description provided for @batchRuleRestartFolder.
  ///
  /// In en, this message translates to:
  /// **'Restart numbering in each folder'**
  String get batchRuleRestartFolder;

  /// No description provided for @batchRuleNumberHelp.
  ///
  /// In en, this message translates to:
  /// **'Numbers follow preview order; excluded items do not use a number. Step can be negative or 0.'**
  String get batchRuleNumberHelp;

  /// No description provided for @batchRuleFind.
  ///
  /// In en, this message translates to:
  /// **'Find'**
  String get batchRuleFind;

  /// No description provided for @batchRuleReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace with (leave empty to delete)'**
  String get batchRuleReplace;

  /// No description provided for @batchRuleCaseSensitive.
  ///
  /// In en, this message translates to:
  /// **'Case sensitive'**
  String get batchRuleCaseSensitive;

  /// No description provided for @batchRuleRegex.
  ///
  /// In en, this message translates to:
  /// **'Regular expression'**
  String get batchRuleRegex;

  /// No description provided for @batchRuleFirstOnly.
  ///
  /// In en, this message translates to:
  /// **'Replace first match only'**
  String get batchRuleFirstOnly;

  /// No description provided for @batchRuleRegexHelp.
  ///
  /// In en, this message translates to:
  /// **'Capture groups: \$1, \$2; full match: \$0; literal \$: \$\$. Example: ^IMG_(\\d+)\$ → Photo_\$1'**
  String get batchRuleRegexHelp;

  /// No description provided for @batchRuleFindRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter text to find to enable this rule.'**
  String get batchRuleFindRequired;

  /// No description provided for @batchRuleBeginning.
  ///
  /// In en, this message translates to:
  /// **'Beginning'**
  String get batchRuleBeginning;

  /// No description provided for @batchRuleEnd.
  ///
  /// In en, this message translates to:
  /// **'End'**
  String get batchRuleEnd;

  /// No description provided for @batchRulePosition.
  ///
  /// In en, this message translates to:
  /// **'Position'**
  String get batchRulePosition;

  /// No description provided for @batchRuleInsertText.
  ///
  /// In en, this message translates to:
  /// **'Text to insert'**
  String get batchRuleInsertText;

  /// No description provided for @batchRuleBeforeChar.
  ///
  /// In en, this message translates to:
  /// **'Before character N'**
  String get batchRuleBeforeChar;

  /// No description provided for @batchRulePositionHelp.
  ///
  /// In en, this message translates to:
  /// **'Positions start at 1; values beyond the end are appended. Combined emoji count as one character.'**
  String get batchRulePositionHelp;

  /// No description provided for @batchRuleFromBeginning.
  ///
  /// In en, this message translates to:
  /// **'From beginning'**
  String get batchRuleFromBeginning;

  /// No description provided for @batchRuleFromEnd.
  ///
  /// In en, this message translates to:
  /// **'From end'**
  String get batchRuleFromEnd;

  /// No description provided for @batchRuleFromChar.
  ///
  /// In en, this message translates to:
  /// **'Starting at character N'**
  String get batchRuleFromChar;

  /// No description provided for @batchRuleCount.
  ///
  /// In en, this message translates to:
  /// **'Count'**
  String get batchRuleCount;

  /// No description provided for @batchRuleDeleteHelp.
  ///
  /// In en, this message translates to:
  /// **'If deletion empties the name, a later insert rule must add text before execution.'**
  String get batchRuleDeleteHelp;

  /// No description provided for @batchRuleUpper.
  ///
  /// In en, this message translates to:
  /// **'UPPERCASE'**
  String get batchRuleUpper;

  /// No description provided for @batchRuleLower.
  ///
  /// In en, this message translates to:
  /// **'lowercase'**
  String get batchRuleLower;

  /// No description provided for @batchRuleFirstUpper.
  ///
  /// In en, this message translates to:
  /// **'Capitalize first letter'**
  String get batchRuleFirstUpper;

  /// No description provided for @batchRuleTitleCase.
  ///
  /// In en, this message translates to:
  /// **'Capitalize Each Word'**
  String get batchRuleTitleCase;

  /// No description provided for @batchRuleTemplate.
  ///
  /// In en, this message translates to:
  /// **'New name template'**
  String get batchRuleTemplate;

  /// No description provided for @batchRuleTemplateHint.
  ///
  /// In en, this message translates to:
  /// **'Course_{n}_{name}'**
  String batchRuleTemplateHint(String n, String name);

  /// No description provided for @batchRuleTemplateHelp.
  ///
  /// In en, this message translates to:
  /// **'{name} original name · {n} sequence · {folder} folder name\n{created} creation date · {modified} modified date · {ext} original extension\nDate format YYYY-MM-DD; missing dates are reported. The template replaces the whole base name; the extension is kept automatically.'**
  String batchRuleTemplateHelp(
    String name,
    String n,
    String folder,
    String created,
    String modified,
    String ext,
  );

  /// No description provided for @batchRuleTrim.
  ///
  /// In en, this message translates to:
  /// **'Trim leading and trailing spaces'**
  String get batchRuleTrim;

  /// No description provided for @batchRuleCollapseSpaces.
  ///
  /// In en, this message translates to:
  /// **'Replace consecutive spaces with one space'**
  String get batchRuleCollapseSpaces;

  /// No description provided for @batchRuleActions.
  ///
  /// In en, this message translates to:
  /// **'Rule actions'**
  String get batchRuleActions;

  /// No description provided for @batchRuleDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Duplicate rule'**
  String get batchRuleDuplicate;

  /// No description provided for @batchRuleRemove.
  ///
  /// In en, this message translates to:
  /// **'Delete rule'**
  String get batchRuleRemove;

  /// No description provided for @batchRuleMoveUp.
  ///
  /// In en, this message translates to:
  /// **'Move rule up'**
  String get batchRuleMoveUp;

  /// No description provided for @batchRuleMoveDown.
  ///
  /// In en, this message translates to:
  /// **'Move rule down'**
  String get batchRuleMoveDown;

  /// No description provided for @batchDlgSavePreset.
  ///
  /// In en, this message translates to:
  /// **'Save preset'**
  String get batchDlgSavePreset;

  /// No description provided for @batchDlgPresetName.
  ///
  /// In en, this message translates to:
  /// **'Preset name'**
  String get batchDlgPresetName;

  /// No description provided for @batchDlgPresetHint.
  ///
  /// In en, this message translates to:
  /// **'Saves rules and order, but not exclusions or manual names'**
  String get batchDlgPresetHint;

  /// No description provided for @batchDlgCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get batchDlgCancel;

  /// No description provided for @batchDlgSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get batchDlgSave;

  /// No description provided for @batchDlgOverwriteTitle.
  ///
  /// In en, this message translates to:
  /// **'Overwrite existing preset?'**
  String get batchDlgOverwriteTitle;

  /// No description provided for @batchDlgOverwriteBody.
  ///
  /// In en, this message translates to:
  /// **'Update the rules in “{name}”.'**
  String batchDlgOverwriteBody(String name);

  /// No description provided for @batchDlgOverwrite.
  ///
  /// In en, this message translates to:
  /// **'Overwrite'**
  String get batchDlgOverwrite;

  /// No description provided for @batchDlgManagePresets.
  ///
  /// In en, this message translates to:
  /// **'Manage presets'**
  String get batchDlgManagePresets;

  /// No description provided for @batchDlgNoPresets.
  ///
  /// In en, this message translates to:
  /// **'No saved presets'**
  String get batchDlgNoPresets;

  /// No description provided for @batchDlgDeletePreset.
  ///
  /// In en, this message translates to:
  /// **'Delete preset'**
  String get batchDlgDeletePreset;

  /// No description provided for @batchDlgDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get batchDlgDone;

  /// No description provided for @batchDlgEditName.
  ///
  /// In en, this message translates to:
  /// **'Edit name individually'**
  String get batchDlgEditName;

  /// No description provided for @batchDlgBaseName.
  ///
  /// In en, this message translates to:
  /// **'Base name'**
  String get batchDlgBaseName;

  /// No description provided for @batchDlgOverrideHelp.
  ///
  /// In en, this message translates to:
  /// **'This name overrides the rule result'**
  String get batchDlgOverrideHelp;

  /// No description provided for @batchDlgExtensionRetained.
  ///
  /// In en, this message translates to:
  /// **'Extension .{extension} is kept automatically'**
  String batchDlgExtensionRetained(String extension);

  /// No description provided for @batchDlgConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get batchDlgConfirm;

  /// No description provided for @batchDlgHelp.
  ///
  /// In en, this message translates to:
  /// **'Instructions'**
  String get batchDlgHelp;

  /// No description provided for @batchDlgClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get batchDlgClose;

  /// No description provided for @batchDlgLoadPreset.
  ///
  /// In en, this message translates to:
  /// **'Load preset (replaces rules and clears manual names)'**
  String get batchDlgLoadPreset;

  /// No description provided for @batchDlgLoad.
  ///
  /// In en, this message translates to:
  /// **'Load preset'**
  String get batchDlgLoad;

  /// No description provided for @batchDlgSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get batchDlgSaving;

  /// No description provided for @batchDlgReset.
  ///
  /// In en, this message translates to:
  /// **'Reset all rules and included items'**
  String get batchDlgReset;

  /// No description provided for @batchDlgRuleInstructions.
  ///
  /// In en, this message translates to:
  /// **'Rules run from top to bottom. Copy, move, or disable them. File extensions stay unchanged.'**
  String get batchDlgRuleInstructions;

  /// No description provided for @batchDlgSortName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get batchDlgSortName;

  /// No description provided for @batchDlgSortCreated.
  ///
  /// In en, this message translates to:
  /// **'Created'**
  String get batchDlgSortCreated;

  /// No description provided for @batchDlgSortModified.
  ///
  /// In en, this message translates to:
  /// **'Modified'**
  String get batchDlgSortModified;

  /// No description provided for @batchDlgSortSize.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get batchDlgSortSize;

  /// No description provided for @batchDlgAscending.
  ///
  /// In en, this message translates to:
  /// **'Ascending'**
  String get batchDlgAscending;

  /// No description provided for @batchDlgDescending.
  ///
  /// In en, this message translates to:
  /// **'Descending'**
  String get batchDlgDescending;

  /// No description provided for @batchDlgFolderSort.
  ///
  /// In en, this message translates to:
  /// **'Folders come first; same names are sorted by folder.'**
  String get batchDlgFolderSort;

  /// No description provided for @batchDlgAddRule.
  ///
  /// In en, this message translates to:
  /// **'＋ Add rule'**
  String get batchDlgAddRule;

  /// No description provided for @batchDlgMaxRules.
  ///
  /// In en, this message translates to:
  /// **'Maximum 50 rules'**
  String get batchDlgMaxRules;

  /// No description provided for @batchDlgPreviewWorking.
  ///
  /// In en, this message translates to:
  /// **'Calculating preview… You can keep editing rules or cancel.'**
  String get batchDlgPreviewWorking;

  /// No description provided for @batchDlgSearch.
  ///
  /// In en, this message translates to:
  /// **'Search original name, new name, or folder'**
  String get batchDlgSearch;

  /// No description provided for @batchDlgFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get batchDlgFilterAll;

  /// No description provided for @batchDlgFilterChanged.
  ///
  /// In en, this message translates to:
  /// **'Changed'**
  String get batchDlgFilterChanged;

  /// No description provided for @batchDlgFilterErrors.
  ///
  /// In en, this message translates to:
  /// **'Issues'**
  String get batchDlgFilterErrors;

  /// No description provided for @batchDlgFilterUnchanged.
  ///
  /// In en, this message translates to:
  /// **'Unchanged'**
  String get batchDlgFilterUnchanged;

  /// No description provided for @batchDlgFilterExcluded.
  ///
  /// In en, this message translates to:
  /// **'Excluded'**
  String get batchDlgFilterExcluded;

  /// No description provided for @batchDlgParticipants.
  ///
  /// In en, this message translates to:
  /// **'Choose included items'**
  String get batchDlgParticipants;

  /// No description provided for @batchDlgIncludeAll.
  ///
  /// In en, this message translates to:
  /// **'Include all'**
  String get batchDlgIncludeAll;

  /// No description provided for @batchDlgOnlyFiles.
  ///
  /// In en, this message translates to:
  /// **'Files only'**
  String get batchDlgOnlyFiles;

  /// No description provided for @batchDlgOnlyFolders.
  ///
  /// In en, this message translates to:
  /// **'Folders only'**
  String get batchDlgOnlyFolders;

  /// No description provided for @batchDlgExcludeAll.
  ///
  /// In en, this message translates to:
  /// **'Exclude all'**
  String get batchDlgExcludeAll;

  /// No description provided for @batchDlgScope.
  ///
  /// In en, this message translates to:
  /// **'Included items'**
  String get batchDlgScope;

  /// No description provided for @batchDlgCopyList.
  ///
  /// In en, this message translates to:
  /// **'Copy list'**
  String get batchDlgCopyList;

  /// No description provided for @batchDlgConflictBlock.
  ///
  /// In en, this message translates to:
  /// **'Name conflict: block execution'**
  String get batchDlgConflictBlock;

  /// No description provided for @batchDlgConflictSuffix.
  ///
  /// In en, this message translates to:
  /// **'Name conflict: append (2), (3)…'**
  String get batchDlgConflictSuffix;

  /// No description provided for @batchDlgNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No items match the filter'**
  String get batchDlgNoMatches;

  /// No description provided for @batchDlgRoot.
  ///
  /// In en, this message translates to:
  /// **'Root'**
  String get batchDlgRoot;

  /// No description provided for @batchDlgFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get batchDlgFile;

  /// No description provided for @batchDlgFolder.
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get batchDlgFolder;

  /// No description provided for @batchDlgTargetFolder.
  ///
  /// In en, this message translates to:
  /// **'Target folder: {folder}'**
  String batchDlgTargetFolder(String folder);

  /// No description provided for @batchDlgEditNameTooltip.
  ///
  /// In en, this message translates to:
  /// **'Edit name individually'**
  String get batchDlgEditNameTooltip;

  /// No description provided for @batchDlgRestoreNameTooltip.
  ///
  /// In en, this message translates to:
  /// **'Restore rule-generated name'**
  String get batchDlgRestoreNameTooltip;

  /// No description provided for @batchDlgCopied.
  ///
  /// In en, this message translates to:
  /// **'Full preview list copied (CSV)'**
  String get batchDlgCopied;

  /// No description provided for @batchDlgCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'Copy failed. Try again.'**
  String get batchDlgCopyFailed;

  /// No description provided for @batchDlgHelpTitle.
  ///
  /// In en, this message translates to:
  /// **'Batch rename instructions'**
  String get batchDlgHelpTitle;

  /// No description provided for @batchDlgHelpDismiss.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get batchDlgHelpDismiss;

  /// No description provided for @batchDlgRulesTab.
  ///
  /// In en, this message translates to:
  /// **'Rules'**
  String get batchDlgRulesTab;

  /// No description provided for @batchDlgPreviewTab.
  ///
  /// In en, this message translates to:
  /// **'Preview ({count})'**
  String batchDlgPreviewTab(String count);

  /// No description provided for @batchDlgRenameCount.
  ///
  /// In en, this message translates to:
  /// **'Rename {count} items'**
  String batchDlgRenameCount(String count);

  /// No description provided for @batchDlgPresetLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load presets. You can still edit and run rules.'**
  String get batchDlgPresetLoadFailed;

  /// No description provided for @batchDlgPreviewFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not calculate preview. Adjust the rules and try again.'**
  String get batchDlgPreviewFailed;

  /// No description provided for @batchDlgSavedName.
  ///
  /// In en, this message translates to:
  /// **'Preset saved: {name}'**
  String batchDlgSavedName(String name);

  /// No description provided for @batchDlgSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Save failed: {error}'**
  String batchDlgSaveFailed(String error);

  /// No description provided for @batchDlgPresetWriteFailed.
  ///
  /// In en, this message translates to:
  /// **'The preset could not be saved.'**
  String get batchDlgPresetWriteFailed;

  /// No description provided for @batchDlgDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Delete failed: {error}'**
  String batchDlgDeleteFailed(String error);

  /// No description provided for @batchDlgSavePresetFallback.
  ///
  /// In en, this message translates to:
  /// **'Save preset'**
  String get batchDlgSavePresetFallback;

  /// No description provided for @batchDlgPreviewSummary.
  ///
  /// In en, this message translates to:
  /// **'Preview · {changes} changes · {conflicts} issues · {excluded} excluded'**
  String batchDlgPreviewSummary(
    String changes,
    String conflicts,
    String excluded,
  );

  /// No description provided for @batchDlgInvalidInput.
  ///
  /// In en, this message translates to:
  /// **'Fix invalid rule inputs. The preview does not include them yet.'**
  String get batchDlgInvalidInput;

  /// No description provided for @batchDlgConflictError.
  ///
  /// In en, this message translates to:
  /// **'Conflicts or invalid names prevent applying. Adjust the rules.'**
  String get batchDlgConflictError;

  /// No description provided for @batchDlgManualNameStatus.
  ///
  /// In en, this message translates to:
  /// **'Manual name'**
  String get batchDlgManualNameStatus;

  /// No description provided for @batchDlgPendingRename.
  ///
  /// In en, this message translates to:
  /// **'Ready to rename'**
  String get batchDlgPendingRename;

  /// No description provided for @batchDlgCsvHeader.
  ///
  /// In en, this message translates to:
  /// **'Original path,Original name,Target path,Status'**
  String get batchDlgCsvHeader;

  /// No description provided for @batchDlgHelpBody.
  ///
  /// In en, this message translates to:
  /// **'1. Choose a preset or enable rules, then copy rules and adjust their order as needed.\n\n2. The preview shows the names that will be used. Search and filters affect display only. Unchecking an item excludes it and recalculates numbering. Edit a name individually or restore the rule result.\n\n3. Resolve all issues before running. Automatic suffixes handle duplicate names without overwriting files. Rename folders that exchange names in separate batches.\n\n4. You can stop later items during execution; the current item finishes first. The results page shows completed changes and lets you undo them. Undo is blocked if the list has changed since execution.\n\nThis changes names and folder paths only; file contents and extensions stay unchanged. Renaming a parent folder does not prevent checked children from being renamed, and renaming a parent moves its children with it.'**
  String get batchDlgHelpBody;

  /// No description provided for @batchDlgPreviewCount.
  ///
  /// In en, this message translates to:
  /// **'Preview ({count})'**
  String batchDlgPreviewCount(String count);

  /// No description provided for @batchBuiltinPhoto.
  ///
  /// In en, this message translates to:
  /// **'Photos: date and number'**
  String get batchBuiltinPhoto;

  /// No description provided for @batchBuiltinCourse.
  ///
  /// In en, this message translates to:
  /// **'Courses: consistent name and number'**
  String get batchBuiltinCourse;

  /// No description provided for @batchBuiltinDownloads.
  ///
  /// In en, this message translates to:
  /// **'Downloads: clean whitespace'**
  String get batchBuiltinDownloads;

  /// No description provided for @taskListDetail.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get taskListDetail;

  /// No description provided for @taskListOwnershipChecking.
  ///
  /// In en, this message translates to:
  /// **'Confirming task ownership'**
  String get taskListOwnershipChecking;

  /// No description provided for @taskListOwnershipFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read task flow record; actions are unavailable'**
  String get taskListOwnershipFailed;

  /// No description provided for @taskListViewFlow.
  ///
  /// In en, this message translates to:
  /// **'View task flow'**
  String get taskListViewFlow;

  /// No description provided for @taskListPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get taskListPause;

  /// No description provided for @taskListClear.
  ///
  /// In en, this message translates to:
  /// **'Clear task'**
  String get taskListClear;

  /// No description provided for @taskListResume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get taskListResume;

  /// No description provided for @taskListRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get taskListRetry;

  /// No description provided for @taskListDismissError.
  ///
  /// In en, this message translates to:
  /// **'Dismiss error'**
  String get taskListDismissError;

  /// No description provided for @taskListRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove from list'**
  String get taskListRemove;

  /// No description provided for @taskListSynthesisErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Synthesis error details'**
  String get taskListSynthesisErrorTitle;

  /// No description provided for @taskListClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get taskListClose;

  /// No description provided for @taskListOriginalExchange.
  ///
  /// In en, this message translates to:
  /// **'Original request and response'**
  String get taskListOriginalExchange;

  /// No description provided for @taskListOriginalRequest.
  ///
  /// In en, this message translates to:
  /// **'Original request body:'**
  String get taskListOriginalRequest;

  /// No description provided for @taskListOriginalResponse.
  ///
  /// In en, this message translates to:
  /// **'Original response body:'**
  String get taskListOriginalResponse;

  /// No description provided for @taskFlowIoTypeText.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get taskFlowIoTypeText;

  /// No description provided for @taskFlowIoTypeAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get taskFlowIoTypeAudio;

  /// No description provided for @taskFlowIoTypeVideo.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get taskFlowIoTypeVideo;

  /// No description provided for @taskFlowIoTypeImage.
  ///
  /// In en, this message translates to:
  /// **'Image'**
  String get taskFlowIoTypeImage;

  /// No description provided for @taskFlowIoTypeLink.
  ///
  /// In en, this message translates to:
  /// **'Link'**
  String get taskFlowIoTypeLink;

  /// No description provided for @taskFlowIoTypeFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get taskFlowIoTypeFile;

  /// No description provided for @taskFlowIoTypeAny.
  ///
  /// In en, this message translates to:
  /// **'Any'**
  String get taskFlowIoTypeAny;

  /// No description provided for @mermaidZoomOut.
  ///
  /// In en, this message translates to:
  /// **'Zoom out'**
  String get mermaidZoomOut;

  /// No description provided for @mermaidZoomIn.
  ///
  /// In en, this message translates to:
  /// **'Zoom in'**
  String get mermaidZoomIn;

  /// No description provided for @mermaidFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Fullscreen'**
  String get mermaidFullscreen;

  /// No description provided for @mermaidSaveButton.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get mermaidSaveButton;

  /// No description provided for @mermaidSourceButton.
  ///
  /// In en, this message translates to:
  /// **'View source'**
  String get mermaidSourceButton;

  /// No description provided for @mermaidDiagramSemantic.
  ///
  /// In en, this message translates to:
  /// **'View diagram'**
  String get mermaidDiagramSemantic;

  /// No description provided for @taskFlowCardCatCatchDeletePersistError.
  ///
  /// In en, this message translates to:
  /// **'Could not save CatCatch child task deletion state. Try again.'**
  String get taskFlowCardCatCatchDeletePersistError;

  /// No description provided for @taskFlowCardSynthesisDeletePersistError.
  ///
  /// In en, this message translates to:
  /// **'Could not save synthesis child task deletion state. Try again.'**
  String get taskFlowCardSynthesisDeletePersistError;

  /// No description provided for @taskFlowCardBackgroundDeletePersistError.
  ///
  /// In en, this message translates to:
  /// **'Could not save background child task deletion state. Try again.'**
  String get taskFlowCardBackgroundDeletePersistError;

  /// No description provided for @mathParseError.
  ///
  /// In en, this message translates to:
  /// **'Math parse error'**
  String get mathParseError;

  /// No description provided for @mermaidEmptyPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'No Mermaid code to render'**
  String get mermaidEmptyPlaceholder;

  /// No description provided for @mathClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get mathClose;

  /// No description provided for @mermaidLoadTimeout.
  ///
  /// In en, this message translates to:
  /// **'Mermaid loading timed out. Check your network and try again.'**
  String get mermaidLoadTimeout;

  /// No description provided for @mermaidCdnLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load Mermaid. Check your network connection and try again.'**
  String get mermaidCdnLoadFailed;

  /// No description provided for @mermaidLoadingDiagram.
  ///
  /// In en, this message translates to:
  /// **'Loading diagram…'**
  String get mermaidLoadingDiagram;

  /// No description provided for @mermaidEngineInitFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not initialize the diagram renderer. Try again.'**
  String get mermaidEngineInitFailed;

  /// No description provided for @mermaidPageTimeout.
  ///
  /// In en, this message translates to:
  /// **'Page load timed out. Try again.'**
  String get mermaidPageTimeout;

  /// No description provided for @mermaidCodeLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load diagram code. Try again.'**
  String get mermaidCodeLoadFailed;

  /// No description provided for @mermaidPageLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Page load failed: {description}'**
  String mermaidPageLoadFailed(String description);

  /// No description provided for @mermaidLoadingEngine.
  ///
  /// In en, this message translates to:
  /// **'Loading rendering engine…'**
  String get mermaidLoadingEngine;

  /// No description provided for @mermaidRenderErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Diagram rendering error'**
  String get mermaidRenderErrorTitle;

  /// No description provided for @taskFlowOutputVideoAudioDownstream.
  ///
  /// In en, this message translates to:
  /// **'Video or audio (filtered by downstream)'**
  String get taskFlowOutputVideoAudioDownstream;

  /// No description provided for @taskFlowOutputUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get taskFlowOutputUnknown;

  /// No description provided for @batchRunCancelledSummary.
  ///
  /// In en, this message translates to:
  /// **'{label} stopped: {completed} succeeded, {failed} failed, {remaining} remaining'**
  String batchRunCancelledSummary(
    String label,
    String completed,
    String failed,
    String remaining,
  );

  /// No description provided for @mermaidRenderErrorPrefix.
  ///
  /// In en, this message translates to:
  /// **'Mermaid render error: {message}'**
  String mermaidRenderErrorPrefix(String message);

  /// No description provided for @mermaidInitializeErrorPrefix.
  ///
  /// In en, this message translates to:
  /// **'Mermaid initialization error: {message}'**
  String mermaidInitializeErrorPrefix(String message);

  /// No description provided for @mermaidResourceError.
  ///
  /// In en, this message translates to:
  /// **'A resource in the Mermaid diagram failed to load.'**
  String get mermaidResourceError;

  /// Localized label or help text for the built-in TaskFlow block parameter.
  ///
  /// In en, this message translates to:
  /// **'Recognition model'**
  String get taskFlowParamRecognitionModel;

  /// Localized label or help text for the built-in TaskFlow block parameter.
  ///
  /// In en, this message translates to:
  /// **'Synthesis model'**
  String get taskFlowParamSynthesisModel;

  /// Localized label or help text for the built-in TaskFlow block parameter.
  ///
  /// In en, this message translates to:
  /// **'Save folder'**
  String get taskFlowParamSaveFolder;

  /// Localized label or help text for the built-in TaskFlow block parameter.
  ///
  /// In en, this message translates to:
  /// **'Resource selection'**
  String get taskFlowParamResourceSelection;

  /// Localized label or help text for the built-in TaskFlow block parameter.
  ///
  /// In en, this message translates to:
  /// **'Output type'**
  String get taskFlowParamOutputType;

  /// Localized label or help text for the built-in TaskFlow block parameter.
  ///
  /// In en, this message translates to:
  /// **'Video save folder'**
  String get taskFlowParamVideoFolder;

  /// Localized label or help text for the built-in TaskFlow block parameter.
  ///
  /// In en, this message translates to:
  /// **'Audio save folder'**
  String get taskFlowParamAudioFolder;

  /// Localized label or help text for the built-in TaskFlow block parameter.
  ///
  /// In en, this message translates to:
  /// **'Expected duration'**
  String get taskFlowParamExpectedDuration;

  /// Localized label or help text for the built-in TaskFlow block parameter.
  ///
  /// In en, this message translates to:
  /// **'Voice'**
  String get taskFlowParamVoice;

  /// Localized label or help text for the built-in TaskFlow block parameter.
  ///
  /// In en, this message translates to:
  /// **'Speech rate'**
  String get taskFlowParamSpeechRate;

  /// Localized label or help text for the built-in TaskFlow block parameter.
  ///
  /// In en, this message translates to:
  /// **'Assistant'**
  String get taskFlowParamAssistant;

  /// Localized label or help text for the built-in TaskFlow block parameter.
  ///
  /// In en, this message translates to:
  /// **'Manual mode lets you choose. Automatic mode follows the existing rules. Ask when ambiguous selects automatically only when there is one safe choice; otherwise it opens the resource list for confirmation.'**
  String get taskFlowHintResourceSelection;

  /// Localized label or help text for the built-in TaskFlow block parameter.
  ///
  /// In en, this message translates to:
  /// **'Choose video or audio explicitly. Follow downstream filters resources by the next block’s input type. If the next block accepts both types or there is no next block, both types are kept.'**
  String get taskFlowHintOutputType;

  /// Localized label or help text for the built-in TaskFlow block parameter.
  ///
  /// In en, this message translates to:
  /// **'Filter resources by video duration. Leave blank to skip filtering.'**
  String get taskFlowHintExpectedDuration;

  /// Localized label or help text for the built-in TaskFlow block parameter.
  ///
  /// In en, this message translates to:
  /// **'Choose a voice. The matching synthesis model is selected automatically.'**
  String get taskFlowHintVoice;

  /// TaskFlow block connection validation message.
  ///
  /// In en, this message translates to:
  /// **'This block type is no longer supported. Replace it or remove this step.'**
  String get taskFlowUiUnsupportedBlockStep;

  /// TaskFlow block connection validation message.
  ///
  /// In en, this message translates to:
  /// **'The next block requires {requiredType}. The downloader can output video or audio. Change the next step or output policy.'**
  String taskFlowUiDownstreamTypeMismatch(String requiredType);

  /// TaskFlow block connection validation message.
  ///
  /// In en, this message translates to:
  /// **'{source} has any type, but “{block}” needs an explicit text, link, image, audio, video, or file type. Change the input type, move or replace the block, or undo the change.'**
  String taskFlowUiAnyTypeMismatch(String source, String block);

  /// TaskFlow block connection validation message.
  ///
  /// In en, this message translates to:
  /// **'{source} has {actualType}, but “{block}” requires {requiredType}. Change the input type, move or replace the block, or undo the change.'**
  String taskFlowUiTypeMismatch(
    String source,
    String actualType,
    String block,
    String requiredType,
  );

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Created date'**
  String get fileManagerSortFieldCreated;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Modified date'**
  String get fileManagerSortFieldModified;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get fileManagerSortFieldName;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get fileManagerSortFieldSize;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'newest first'**
  String get fileManagerSortDateNewest;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'oldest first'**
  String get fileManagerSortDateOldest;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'largest first'**
  String get fileManagerSortSizeLargest;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'smallest first'**
  String get fileManagerSortSizeSmallest;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get catcatchStatusRunning;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get catcatchStatusCompleted;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get catcatchStatusFailed;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get catcatchStatusPaused;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Waiting'**
  String get catcatchStatusWaiting;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Fetching webpage'**
  String get catcatchStepFetching;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Analyzing media'**
  String get catcatchStepAnalyzing;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Parsing playlist'**
  String get catcatchStepParsingPlaylist;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Filtering by duration'**
  String get catcatchStepFiltering;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Waiting for selection'**
  String get catcatchStepUserSelecting;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get catcatchStepDownloading;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Converting/merging'**
  String get catcatchStepConverting;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Saving locally'**
  String get catcatchStepSaving;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Connecting to server'**
  String get bgStepConnectServer;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Uploading images'**
  String get bgStepUploadImage;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Waiting for recognition'**
  String get bgStepWaitRecognition;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Parsing result'**
  String get bgStepParseResult;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Saving file'**
  String get bgStepSaveFile;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Uploading audio'**
  String get bgStepUploadAudio;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Transcribing'**
  String get bgStepTranscribing;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Receiving result'**
  String get bgStepReceiveResult;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Separating audio'**
  String get bgStepSeparateAudio;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Saving to file'**
  String get bgStepSaveToFile;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Sending request'**
  String get bgStepSendRequest;

  /// Localized app-owned task state, step, or sort presentation.
  ///
  /// In en, this message translates to:
  /// **'Waiting for reply'**
  String get bgStepWaitReply;

  /// Alphabetical file sort direction.
  ///
  /// In en, this message translates to:
  /// **'A to Z'**
  String get fileManagerSortNameAscending;

  /// Alphabetical file sort direction.
  ///
  /// In en, this message translates to:
  /// **'Z to A'**
  String get fileManagerSortNameDescending;

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'This task flow has no steps. Add a block first.'**
  String get taskFlowValidationNoSteps;

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'Add at least one input to run this task flow.'**
  String get taskFlowValidationInputRequired;

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'This task flow was deleted. Select it again.'**
  String get taskFlowValidationFlowRemoved;

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'The initial input type changed. Choose the run input again.'**
  String get taskFlowValidationInputTypeChanged;

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'This older record has no run snapshot. Retry using the latest configuration.'**
  String get taskFlowValidationSnapshotMissing;

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'The assistant model is missing or unavailable. Select a model on the chat page or set a default model for the assistant.'**
  String get taskFlowValidationAssistantModelMissing;

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'A saved step file is missing, empty, or unreadable. Run the task flow again.'**
  String get taskFlowValidationSavedFileUnavailable;

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'This block type is no longer supported. Replace or remove this step.'**
  String get taskFlowValidationUnsupportedBlock;

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'The next block requires {requiredType}. The downloader can output audio or video. Change the next step or output policy.'**
  String taskFlowValidationDownstreamMismatch(String requiredType);

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'“{parameter}” is required for “{block}”. Configure it in the block settings.'**
  String taskFlowValidationRequiredParameter(String parameter, String block);

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'The legacy model selection needs confirmation. Choose the model again in “{block}” settings.'**
  String taskFlowValidationLegacyModel(String block);

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'The model is missing or unavailable from its provider. Choose it again in “{block}” settings and check the provider URL and key.'**
  String taskFlowValidationModelUnavailable(String block);

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'The assistant is missing or was deleted. Choose it again in “{block}” settings.'**
  String taskFlowValidationAssistantUnavailable(String block);

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'The assistant model was deleted or its provider configuration is unavailable. Choose a model again in assistant settings.'**
  String get taskFlowValidationAssistantModelUnavailable;

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'The resource selection policy or output type is invalid. Choose it again in “{block}” settings.'**
  String taskFlowValidationPolicyInvalid(String block);

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'The output type is invalid. Choose it again in “{block}” settings.'**
  String taskFlowValidationOutputInvalid(String block);

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'The resource selection policy is invalid. Choose it again in “{block}” settings.'**
  String taskFlowValidationResourcePolicyInvalid(String block);

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'Input {index}: The file is missing, empty, or unreadable. Choose it again.'**
  String taskFlowValidationInputFileUnavailable(String index);

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'Input {index}: Enter a valid HTTP or HTTPS link.'**
  String taskFlowValidationInputUrlInvalid(String index);

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'Input {index}: {error}'**
  String taskFlowValidationInputError(String index, String error);

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'At most 50 rules are allowed.'**
  String get batchRuleValidationMaxRules;

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'The number of digits must be from 1 to 12.'**
  String get batchRuleValidationDigits;

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'The starting number and step must be within ±999,999,999.'**
  String get batchRuleValidationNumberRange;

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'The replacement rule is too long.'**
  String get batchRuleValidationReplacementLength;

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'The regular expression is invalid.'**
  String get batchRuleValidationRegex;

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'The deletion position must start at 1.'**
  String get batchRuleValidationDeleteIndex;

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'The inserted text is too long.'**
  String get batchRuleValidationInsertLength;

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'Invalid template number settings: digits must be 1 to 12 and start/step within ±999,999,999.'**
  String get batchRuleValidationTemplateNumber;

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'The template is too long.'**
  String get batchRuleValidationTemplateLength;

  /// Localized user-facing TaskFlow or batch rule validation message.
  ///
  /// In en, this message translates to:
  /// **'Unknown template variable or an unclosed brace.'**
  String get batchRuleValidationTemplateVariable;

  /// Visible label for a built-in batch rename operation.
  ///
  /// In en, this message translates to:
  /// **'Add numbering'**
  String get batchRuleTypeNumber;

  /// Visible label for a built-in batch rename operation.
  ///
  /// In en, this message translates to:
  /// **'Find and replace'**
  String get batchRuleTypeReplace;

  /// Visible label for a built-in batch rename operation.
  ///
  /// In en, this message translates to:
  /// **'Insert text'**
  String get batchRuleTypeInsert;

  /// Visible label for a built-in batch rename operation.
  ///
  /// In en, this message translates to:
  /// **'Delete characters'**
  String get batchRuleTypeDelete;

  /// Visible label for a built-in batch rename operation.
  ///
  /// In en, this message translates to:
  /// **'Change case'**
  String get batchRuleTypeCase;

  /// Visible label for a built-in batch rename operation.
  ///
  /// In en, this message translates to:
  /// **'Name template'**
  String get batchRuleTypeTemplate;

  /// Visible label for a built-in batch rename operation.
  ///
  /// In en, this message translates to:
  /// **'Clean whitespace'**
  String get batchRuleTypeCleanup;

  /// Localized TaskFlow input validation message.
  ///
  /// In en, this message translates to:
  /// **'Input {index}: Enter text or choose a file.'**
  String taskFlowValidationInputEmpty(String index);

  /// Localized TaskFlow input validation message.
  ///
  /// In en, this message translates to:
  /// **'Input {index}: The image is over 20 MB. Choose a smaller image.'**
  String taskFlowValidationImageTooLarge(String index);

  /// Localized TaskFlow input validation message.
  ///
  /// In en, this message translates to:
  /// **'Input {index}: The attachment is over 10 MB. Choose a smaller file.'**
  String taskFlowValidationAttachmentTooLarge(String index);

  /// Localized TaskFlow input validation message.
  ///
  /// In en, this message translates to:
  /// **'Input {index}: The file is {actualType}, but {requiredType} is required. Choose another file.'**
  String taskFlowValidationFileTypeMismatch(
    String index,
    String actualType,
    String requiredType,
  );

  /// Localized TaskFlow input validation message.
  ///
  /// In en, this message translates to:
  /// **'Input {index}: Assistant chat does not support SVG image attachments. Convert it to PNG or JPEG.'**
  String taskFlowValidationSvgUnsupported(String index);

  /// Localized TaskFlow input validation message.
  ///
  /// In en, this message translates to:
  /// **'Input {index}: Assistant chat does not support {mime} image attachments. Convert it to PNG, JPEG, GIF, or WebP.'**
  String taskFlowValidationImageMimeUnsupported(String index, String mime);

  /// Localized TaskFlow input validation message.
  ///
  /// In en, this message translates to:
  /// **'Input {index}: Assistant chat does not support {mime} audio attachments. Convert it to MP3, WAV, or M4A.'**
  String taskFlowValidationAudioMimeUnsupported(String index, String mime);

  /// Localized TaskFlow input validation message.
  ///
  /// In en, this message translates to:
  /// **'Input {index}: This Anthropic chat format does not support {type} attachments. Choose an assistant that supports this media.'**
  String taskFlowValidationEndpointMediaUnsupported(String index, String type);

  /// Localized TaskFlow input validation message.
  ///
  /// In en, this message translates to:
  /// **'Input {index}: This Anthropic chat format supports only image and PDF attachments. Choose a supported file.'**
  String taskFlowValidationEndpointPdfOnly(String index);

  /// Localized TaskFlow input validation message.
  ///
  /// In en, this message translates to:
  /// **'Input {index}: Assistant chat could not compress the image below 10 MB. Choose a smaller image.'**
  String taskFlowValidationImageCompressionFailed(String index);

  /// Localized TaskFlow input validation message.
  ///
  /// In en, this message translates to:
  /// **'Input {index}: The text attachment is not valid UTF-8. Convert it and try again.'**
  String taskFlowValidationTextEncodingFailed(String index);

  /// No description provided for @assistantParamValueTypeString.
  ///
  /// In en, this message translates to:
  /// **'String'**
  String get assistantParamValueTypeString;

  /// No description provided for @assistantParamValueTypeNumber.
  ///
  /// In en, this message translates to:
  /// **'Number'**
  String get assistantParamValueTypeNumber;

  /// No description provided for @assistantParamValueTypeBoolean.
  ///
  /// In en, this message translates to:
  /// **'Boolean'**
  String get assistantParamValueTypeBoolean;

  /// No description provided for @assistantParamValueTypeJson.
  ///
  /// In en, this message translates to:
  /// **'JSON'**
  String get assistantParamValueTypeJson;

  /// No description provided for @providerRequiredFields.
  ///
  /// In en, this message translates to:
  /// **'Provider name, API URL, and key are required.'**
  String get providerRequiredFields;

  /// No description provided for @providerJsonSizePositive.
  ///
  /// In en, this message translates to:
  /// **'Request JSON size must be a positive MiB value.'**
  String get providerJsonSizePositive;

  /// No description provided for @providerCustomParamRequired.
  ///
  /// In en, this message translates to:
  /// **'Custom parameter name and value are required.'**
  String get providerCustomParamRequired;

  /// No description provided for @providerParamNameInvalid.
  ///
  /// In en, this message translates to:
  /// **'Parameter name is invalid (dot-separated segments cannot be empty): {name}'**
  String providerParamNameInvalid(String name);

  /// No description provided for @providerParamAlreadyExists.
  ///
  /// In en, this message translates to:
  /// **'Parameter already exists: {name}'**
  String providerParamAlreadyExists(String name);

  /// No description provided for @providerParamInvalidJson.
  ///
  /// In en, this message translates to:
  /// **'Default value for parameter \"{name}\" is not valid JSON: {value}'**
  String providerParamInvalidJson(String name, String value);

  /// No description provided for @providerParamOptionsRequired.
  ///
  /// In en, this message translates to:
  /// **'Numeric options for parameter \"{name}\" cannot be empty.'**
  String providerParamOptionsRequired(String name);

  /// No description provided for @providerParamInvalidNumber.
  ///
  /// In en, this message translates to:
  /// **'Value for parameter \"{name}\" is not a valid number: {value}'**
  String providerParamInvalidNumber(String name, String value);

  /// No description provided for @providerReasoningIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Complete the reasoning toggle before enabling other reasoning parameters.'**
  String get providerReasoningIncomplete;

  /// No description provided for @providerReasoningError.
  ///
  /// In en, this message translates to:
  /// **'Reasoning parameter error: {error}'**
  String providerReasoningError(String error);

  /// No description provided for @providerParamNameConflict.
  ///
  /// In en, this message translates to:
  /// **'Reasoning and custom parameters have the same name: {name}'**
  String providerParamNameConflict(String name);

  /// No description provided for @providerMaxTokensMissing.
  ///
  /// In en, this message translates to:
  /// **'Maximum output tokens is enabled, but no value was entered.'**
  String get providerMaxTokensMissing;

  /// No description provided for @providerMaxTokensPositive.
  ///
  /// In en, this message translates to:
  /// **'Maximum output tokens must be a positive integer.'**
  String get providerMaxTokensPositive;

  /// No description provided for @providerSeedInteger.
  ///
  /// In en, this message translates to:
  /// **'Random seed must be an integer.'**
  String get providerSeedInteger;

  /// No description provided for @providerNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get providerNotConfigured;

  /// No description provided for @providerAudioChunkingTitle.
  ///
  /// In en, this message translates to:
  /// **'Audio chunking'**
  String get providerAudioChunkingTitle;

  /// No description provided for @providerAudioChunkingHint.
  ///
  /// In en, this message translates to:
  /// **'Smart chunking analyzes the audio and candidate cuts, preferring sentence endings. Chunks do not overlap.'**
  String get providerAudioChunkingHint;

  /// No description provided for @providerChunkingMode.
  ///
  /// In en, this message translates to:
  /// **'Chunking method'**
  String get providerChunkingMode;

  /// No description provided for @providerChunkNone.
  ///
  /// In en, this message translates to:
  /// **'No chunking'**
  String get providerChunkNone;

  /// No description provided for @providerChunkSmart.
  ///
  /// In en, this message translates to:
  /// **'Smart chunking (recommended)'**
  String get providerChunkSmart;

  /// No description provided for @providerChunkFixedDuration.
  ///
  /// In en, this message translates to:
  /// **'Fixed-duration chunks'**
  String get providerChunkFixedDuration;

  /// No description provided for @providerChunkFixedSize.
  ///
  /// In en, this message translates to:
  /// **'Fixed-size chunks'**
  String get providerChunkFixedSize;

  /// No description provided for @providerCompressionAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic · lossless preferred'**
  String get providerCompressionAuto;

  /// No description provided for @providerCompressionAutoDescription.
  ///
  /// In en, this message translates to:
  /// **'Sends the original when it fits the limit; tries lossless FLAC when it exceeds the limit.'**
  String get providerCompressionAutoDescription;

  /// No description provided for @providerCompressionTitle.
  ///
  /// In en, this message translates to:
  /// **'Compression encoding'**
  String get providerCompressionTitle;

  /// No description provided for @providerCompressionHint.
  ///
  /// In en, this message translates to:
  /// **'When enabled, the general fallback first compresses the full WAV. If the encoded file or request body still exceeds the limit, the source PCM is chunked and encoded. Chunks are encoded again as they are sent to keep memory use bounded.'**
  String get providerCompressionHint;

  /// No description provided for @providerCompressionMode.
  ///
  /// In en, this message translates to:
  /// **'Compression method'**
  String get providerCompressionMode;

  /// No description provided for @providerCompressionNone.
  ///
  /// In en, this message translates to:
  /// **'None (send as is)'**
  String get providerCompressionNone;

  /// No description provided for @providerCompressionAdpcm.
  ///
  /// In en, this message translates to:
  /// **'ADPCM (~4x compression)'**
  String get providerCompressionAdpcm;

  /// No description provided for @providerCompressionFlac.
  ///
  /// In en, this message translates to:
  /// **'FLAC (lossless, ~2x, recommended)'**
  String get providerCompressionFlac;

  /// No description provided for @providerCompressionAdpcmDescription.
  ///
  /// In en, this message translates to:
  /// **'IMA ADPCM, lossy 4:1 compression. Pure Dart implementation; audio quality suits transcription.'**
  String get providerCompressionAdpcmDescription;

  /// No description provided for @providerCompressionFlacDescription.
  ///
  /// In en, this message translates to:
  /// **'Lossless FLAC compression, implemented in pure Dart. Reduces size by about half.'**
  String get providerCompressionFlacDescription;

  /// No description provided for @providerCompressionWavDescription.
  ///
  /// In en, this message translates to:
  /// **'No compression; send as a WAV file.'**
  String get providerCompressionWavDescription;

  /// No description provided for @providerLlmParams.
  ///
  /// In en, this message translates to:
  /// **'LLM parameters'**
  String get providerLlmParams;

  /// No description provided for @providerEnabledParamsHelp.
  ///
  /// In en, this message translates to:
  /// **'Enabled parameters are sent as defaults in API requests.'**
  String get providerEnabledParamsHelp;

  /// No description provided for @providerTemperatureLabel.
  ///
  /// In en, this message translates to:
  /// **'Temperature'**
  String get providerTemperatureLabel;

  /// No description provided for @providerTemperatureHelp.
  ///
  /// In en, this message translates to:
  /// **'Controls output randomness; higher values are more creative.'**
  String get providerTemperatureHelp;

  /// No description provided for @providerTopPHelp.
  ///
  /// In en, this message translates to:
  /// **'Nucleus sampling parameter that controls cumulative probability for word selection.'**
  String get providerTopPHelp;

  /// No description provided for @providerFrequencyPenaltyLabel.
  ///
  /// In en, this message translates to:
  /// **'Frequency penalty'**
  String get providerFrequencyPenaltyLabel;

  /// No description provided for @providerFrequencyPenaltyHelp.
  ///
  /// In en, this message translates to:
  /// **'Reduces repeated words; negative values increase repetition.'**
  String get providerFrequencyPenaltyHelp;

  /// No description provided for @providerPresencePenaltyLabel.
  ///
  /// In en, this message translates to:
  /// **'Presence penalty'**
  String get providerPresencePenaltyLabel;

  /// No description provided for @providerPresencePenaltyHelp.
  ///
  /// In en, this message translates to:
  /// **'Encourages new topics; negative values encourage returning to previous topics.'**
  String get providerPresencePenaltyHelp;

  /// No description provided for @providerMaxOutputTokensLabel.
  ///
  /// In en, this message translates to:
  /// **'Maximum output tokens'**
  String get providerMaxOutputTokensLabel;

  /// No description provided for @providerOptionalExample.
  ///
  /// In en, this message translates to:
  /// **'Optional, e.g. {example}'**
  String providerOptionalExample(String example);

  /// No description provided for @providerResponseTokensHelp.
  ///
  /// In en, this message translates to:
  /// **'Maximum number of tokens generated per response.'**
  String get providerResponseTokensHelp;

  /// No description provided for @providerSeedLabel.
  ///
  /// In en, this message translates to:
  /// **'Random seed'**
  String get providerSeedLabel;

  /// No description provided for @providerSeedHelp.
  ///
  /// In en, this message translates to:
  /// **'Set this to make output reproducible.'**
  String get providerSeedHelp;

  /// No description provided for @providerChunkSmartDescription.
  ///
  /// In en, this message translates to:
  /// **'Analyzes audio and candidate cuts, preferring sentence endings or long silences without overlap. Defaults: 20s minimum / 45s target / 60s maximum. Used only by the general fallback; compression chunking supports PCM WAV only.'**
  String get providerChunkSmartDescription;

  /// No description provided for @providerChunkDurationDescription.
  ///
  /// In en, this message translates to:
  /// **'Splits every N seconds (60 by default). Simple, but may cut off speech. Used only by the general fallback; compression chunking supports PCM WAV only.'**
  String get providerChunkDurationDescription;

  /// No description provided for @providerChunkSizeDescription.
  ///
  /// In en, this message translates to:
  /// **'Initially splits by audio data size, then refines by encoded file and request body size. Used only by the general fallback; compression chunking supports PCM WAV only.'**
  String get providerChunkSizeDescription;

  /// No description provided for @providerChunkNoneDescription.
  ///
  /// In en, this message translates to:
  /// **'No chunking. The file is rejected if it exceeds the limit after full compression.'**
  String get providerChunkNoneDescription;

  /// No description provided for @providerNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Provider name'**
  String get providerNameLabel;

  /// No description provided for @providerNameHint.
  ///
  /// In en, this message translates to:
  /// **'Enter provider name'**
  String get providerNameHint;

  /// No description provided for @providerApiUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'API URL'**
  String get providerApiUrlLabel;

  /// No description provided for @providerApiUrlHint.
  ///
  /// In en, this message translates to:
  /// **'Enter the full API endpoint URL'**
  String get providerApiUrlHint;

  /// No description provided for @providerApiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Hint: {hint}'**
  String providerApiKeyHint(String hint);

  /// No description provided for @providerEndpointTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'Endpoint type'**
  String get providerEndpointTypeLabel;

  /// No description provided for @providerEndpointOpenAi.
  ///
  /// In en, this message translates to:
  /// **'OpenAI compatible (Chat Completions)'**
  String get providerEndpointOpenAi;

  /// No description provided for @providerEndpointAnthropic.
  ///
  /// In en, this message translates to:
  /// **'Anthropic format (Messages API)'**
  String get providerEndpointAnthropic;

  /// No description provided for @providerAnthropicEndpointHelp.
  ///
  /// In en, this message translates to:
  /// **'Uses the official Anthropic Messages API format (x-api-key header). API URL example: https://api.anthropic.com/v1/messages'**
  String get providerAnthropicEndpointHelp;

  /// No description provided for @providerOpenAiEndpointHelp.
  ///
  /// In en, this message translates to:
  /// **'Uses the official OpenAI Chat Completions compatible format (Bearer header). API URL example: https://api.openai.com/v1/chat/completions'**
  String get providerOpenAiEndpointHelp;

  /// No description provided for @providerRequestJsonDefault.
  ///
  /// In en, this message translates to:
  /// **'Default request JSON size'**
  String get providerRequestJsonDefault;

  /// No description provided for @providerUseAppDefault.
  ///
  /// In en, this message translates to:
  /// **'Leave empty to use the app default'**
  String get providerUseAppDefault;

  /// No description provided for @providerModelJsonBudgetHelp.
  ///
  /// In en, this message translates to:
  /// **'Models can override this value. If neither the provider nor model sets it, the default is 20 MiB.'**
  String get providerModelJsonBudgetHelp;

  /// No description provided for @providerRequestParamsHelp.
  ///
  /// In en, this message translates to:
  /// **'Requests use all enabled provider and model parameters. When names overlap, the model value takes precedence.'**
  String get providerRequestParamsHelp;

  /// No description provided for @providerUploadSettings.
  ///
  /// In en, this message translates to:
  /// **'Upload settings'**
  String get providerUploadSettings;

  /// No description provided for @providerUploadMethodHelp.
  ///
  /// In en, this message translates to:
  /// **'Audio upload methods and size limits vary by provider.'**
  String get providerUploadMethodHelp;

  /// No description provided for @providerUploadMethod.
  ///
  /// In en, this message translates to:
  /// **'Upload method'**
  String get providerUploadMethod;

  /// No description provided for @providerMultipart.
  ///
  /// In en, this message translates to:
  /// **'Multipart (general)'**
  String get providerMultipart;

  /// No description provided for @providerUrlUpload.
  ///
  /// In en, this message translates to:
  /// **'URL'**
  String get providerUrlUpload;

  /// No description provided for @providerMaxUploadSize.
  ///
  /// In en, this message translates to:
  /// **'Maximum upload size'**
  String get providerMaxUploadSize;

  /// No description provided for @providerFallbackStrategy.
  ///
  /// In en, this message translates to:
  /// **'Fallback strategy'**
  String get providerFallbackStrategy;

  /// No description provided for @providerFallbackMethod.
  ///
  /// In en, this message translates to:
  /// **'Fallback method'**
  String get providerFallbackMethod;

  /// No description provided for @providerPreprocessing.
  ///
  /// In en, this message translates to:
  /// **'Audio preprocessing'**
  String get providerPreprocessing;

  /// No description provided for @providerPreprocessingHelp.
  ///
  /// In en, this message translates to:
  /// **'Reduces audio file size, but resampling can change the audio and may affect transcription accuracy.'**
  String get providerPreprocessingHelp;

  /// No description provided for @providerPreprocessingMethod.
  ///
  /// In en, this message translates to:
  /// **'Preprocessing method'**
  String get providerPreprocessingMethod;

  /// No description provided for @providerUploadMultipartHelp.
  ///
  /// In en, this message translates to:
  /// **'Direct multipart/form-data upload. The request body includes audio, form fields, and multipart boundaries.'**
  String get providerUploadMultipartHelp;

  /// No description provided for @providerUploadBase64Help.
  ///
  /// In en, this message translates to:
  /// **'Sends Base64 in JSON, which can bypass some providers’ multipart-specific limits. Base64 expansion and JSON fields count toward the upload limit.'**
  String get providerUploadBase64Help;

  /// No description provided for @providerUploadUrlHelp.
  ///
  /// In en, this message translates to:
  /// **'Provide a public URL for the provider to download. Supports very large files (e.g. Together AI 1 GB).'**
  String get providerUploadUrlHelp;

  /// No description provided for @providerUploadBudgetHelp.
  ///
  /// In en, this message translates to:
  /// **'This value triggers raw-audio fallback and limits the final request body. The app checks raw audio, encoded files, and upload size. Multipart includes form fields and boundaries; Base64 JSON includes encoding expansion and fields. The 25 MB default matches the OpenAI audio API limit.'**
  String get providerUploadBudgetHelp;

  /// No description provided for @providerFallbackTriggerHelp.
  ///
  /// In en, this message translates to:
  /// **'Triggered when raw audio or the complete request body exceeds its limit. Specific fallback (Base64) takes priority over general fallback (compression/chunking).'**
  String get providerFallbackTriggerHelp;

  /// No description provided for @providerFallbackNone.
  ///
  /// In en, this message translates to:
  /// **'None (reject immediately)'**
  String get providerFallbackNone;

  /// No description provided for @providerFallbackSpecific.
  ///
  /// In en, this message translates to:
  /// **'Specific fallback (Base64)'**
  String get providerFallbackSpecific;

  /// No description provided for @providerFallbackGeneric.
  ///
  /// In en, this message translates to:
  /// **'General fallback (compression/chunking)'**
  String get providerFallbackGeneric;

  /// No description provided for @providerFallbackAll.
  ///
  /// In en, this message translates to:
  /// **'Try all (recommended)'**
  String get providerFallbackAll;

  /// No description provided for @providerFallbackSpecificHelp.
  ///
  /// In en, this message translates to:
  /// **'Try Base64 JSON. Send only if the request body, including Base64 expansion and JSON fields, fits the limit.'**
  String get providerFallbackSpecificHelp;

  /// No description provided for @providerFallbackGenericHelp.
  ///
  /// In en, this message translates to:
  /// **'If enabled, compress the full WAV first. If it still exceeds the limit and chunking is enabled, split the source PCM and encode each chunk. PCM WAV only.'**
  String get providerFallbackGenericHelp;

  /// No description provided for @providerFallbackAllHelp.
  ///
  /// In en, this message translates to:
  /// **'Try Base64 within the request-body limit first. Then, if enabled, compress the full WAV; if it still exceeds the limit and chunking is enabled, split the source PCM and encode each chunk. PCM WAV only.'**
  String get providerFallbackAllHelp;

  /// No description provided for @providerFallbackRejectHelp.
  ///
  /// In en, this message translates to:
  /// **'Reject the file if it exceeds the limit; do not try a fallback.'**
  String get providerFallbackRejectHelp;

  /// No description provided for @providerPreprocessNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get providerPreprocessNone;

  /// No description provided for @providerPreprocessResample.
  ///
  /// In en, this message translates to:
  /// **'WAV resampling (16 kHz mono)'**
  String get providerPreprocessResample;

  /// No description provided for @providerPreprocessResampleHelp.
  ///
  /// In en, this message translates to:
  /// **'Resamples to 16 kHz and mixes to mono; this can change the audio.'**
  String get providerPreprocessResampleHelp;

  /// No description provided for @providerPreprocessNoneHelp.
  ///
  /// In en, this message translates to:
  /// **'No preprocessing; send as is.'**
  String get providerPreprocessNoneHelp;

  /// No description provided for @assistantDefaultsScopeHelp.
  ///
  /// In en, this message translates to:
  /// **'Default model and tools apply only to new conversations created under this assistant. Existing conversations keep their own settings. Tool output truncation applies to all conversations.'**
  String get assistantDefaultsScopeHelp;

  /// No description provided for @assistantDefaultModelTitle.
  ///
  /// In en, this message translates to:
  /// **'Default model'**
  String get assistantDefaultModelTitle;

  /// No description provided for @assistantDefaultModelHelp.
  ///
  /// In en, this message translates to:
  /// **'Model used for new conversations; leave unset to let the conversation choose.'**
  String get assistantDefaultModelHelp;

  /// No description provided for @assistantNoDefault.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get assistantNoDefault;

  /// No description provided for @assistantNoModelsAvailable.
  ///
  /// In en, this message translates to:
  /// **'No models available. Configure an LLM provider in Settings.'**
  String get assistantNoModelsAvailable;

  /// No description provided for @assistantDefaultToolsTitle.
  ///
  /// In en, this message translates to:
  /// **'Default enabled tools'**
  String get assistantDefaultToolsTitle;

  /// No description provided for @assistantDisabledToolsHelp.
  ///
  /// In en, this message translates to:
  /// **'Disabled tools will not be enabled automatically in new conversations.'**
  String get assistantDisabledToolsHelp;

  /// No description provided for @assistantUnconfiguredToolsHelp.
  ///
  /// In en, this message translates to:
  /// **'Default tools are not configured. New conversations will enable all tools automatically.'**
  String get assistantUnconfiguredToolsHelp;

  /// No description provided for @assistantEnableAll.
  ///
  /// In en, this message translates to:
  /// **'Enable all'**
  String get assistantEnableAll;

  /// No description provided for @assistantDisableAll.
  ///
  /// In en, this message translates to:
  /// **'Disable all'**
  String get assistantDisableAll;

  /// No description provided for @assistantNoToolsAvailable.
  ///
  /// In en, this message translates to:
  /// **'No tools available'**
  String get assistantNoToolsAvailable;

  /// No description provided for @assistantTruncateToolOutput.
  ///
  /// In en, this message translates to:
  /// **'Tool output truncation'**
  String get assistantTruncateToolOutput;

  /// No description provided for @assistantTruncateToolOutputHelp.
  ///
  /// In en, this message translates to:
  /// **'Maximum characters in each tool result before it is sent to the model. Applies to all conversations under this assistant.'**
  String get assistantTruncateToolOutputHelp;

  /// No description provided for @assistantEnableTruncation.
  ///
  /// In en, this message translates to:
  /// **'Enable truncation'**
  String get assistantEnableTruncation;

  /// No description provided for @assistantTruncatedTo.
  ///
  /// In en, this message translates to:
  /// **'Long results are truncated to {count} characters'**
  String assistantTruncatedTo(String count);

  /// No description provided for @assistantSendFullResult.
  ///
  /// In en, this message translates to:
  /// **'Send full result (no model-input truncation)'**
  String get assistantSendFullResult;

  /// No description provided for @assistantMaxCharacters.
  ///
  /// In en, this message translates to:
  /// **'Maximum characters'**
  String get assistantMaxCharacters;

  /// No description provided for @assistantCharactersNotTokens.
  ///
  /// In en, this message translates to:
  /// **'Unit: characters (not tokens)'**
  String get assistantCharactersNotTokens;

  /// No description provided for @assistantDefaultCharacterCount.
  ///
  /// In en, this message translates to:
  /// **'Default: {count}'**
  String assistantDefaultCharacterCount(String count);

  /// No description provided for @assistantCharacterRange.
  ///
  /// In en, this message translates to:
  /// **'Valid range: {minimum}–{maximum} characters'**
  String assistantCharacterRange(String minimum, String maximum);

  /// No description provided for @assistantNewConversationPreview.
  ///
  /// In en, this message translates to:
  /// **'New conversation preview'**
  String get assistantNewConversationPreview;

  /// No description provided for @assistantEnabledToolCount.
  ///
  /// In en, this message translates to:
  /// **'{enabled} / {total} enabled'**
  String assistantEnabledToolCount(String enabled, String total);

  /// No description provided for @assistantAllToolsAutoEnabled.
  ///
  /// In en, this message translates to:
  /// **'All tools are enabled automatically (not configured)'**
  String get assistantAllToolsAutoEnabled;

  /// No description provided for @assistantMoreActions.
  ///
  /// In en, this message translates to:
  /// **'More actions'**
  String get assistantMoreActions;

  /// No description provided for @assistantChooseEmoji.
  ///
  /// In en, this message translates to:
  /// **'Choose emoji'**
  String get assistantChooseEmoji;

  /// No description provided for @assistantNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Assistant name'**
  String get assistantNameLabel;

  /// No description provided for @assistantDescriptionOptional.
  ///
  /// In en, this message translates to:
  /// **'Description (optional)'**
  String get assistantDescriptionOptional;

  /// No description provided for @assistantSelectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose an assistant'**
  String get assistantSelectionTitle;

  /// No description provided for @assistantMarketTooltip.
  ///
  /// In en, this message translates to:
  /// **'Assistant marketplace'**
  String get assistantMarketTooltip;

  /// No description provided for @assistantDefaultPrompt.
  ///
  /// In en, this message translates to:
  /// **'You are a helpful AI assistant. Answer the user\'s questions clearly and helpfully.'**
  String get assistantDefaultPrompt;

  /// No description provided for @assistantCreateNew.
  ///
  /// In en, this message translates to:
  /// **'Create assistant'**
  String get assistantCreateNew;

  /// No description provided for @assistantEmptyState.
  ///
  /// In en, this message translates to:
  /// **'No assistants yet. Create one to get started.'**
  String get assistantEmptyState;

  /// No description provided for @assistantCreate.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get assistantCreate;

  /// No description provided for @assistantReorderHint.
  ///
  /// In en, this message translates to:
  /// **'Long-press and drag to reorder assistants'**
  String get assistantReorderHint;

  /// No description provided for @assistantNewNameHint.
  ///
  /// In en, this message translates to:
  /// **'Enter assistant name'**
  String get assistantNewNameHint;

  /// No description provided for @assistantNewDescriptionHint.
  ///
  /// In en, this message translates to:
  /// **'Briefly describe what this assistant does'**
  String get assistantNewDescriptionHint;

  /// No description provided for @assistantDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete assistant'**
  String get assistantDeleteTitle;

  /// No description provided for @assistantDeleteConfirmation.
  ///
  /// In en, this message translates to:
  /// **'Delete assistant “{name}”? This action cannot be undone.'**
  String assistantDeleteConfirmation(String name);

  /// No description provided for @assistantEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit assistant'**
  String get assistantEditTitle;

  /// No description provided for @assistantBasicTab.
  ///
  /// In en, this message translates to:
  /// **'Basic settings'**
  String get assistantBasicTab;

  /// No description provided for @assistantParametersTab.
  ///
  /// In en, this message translates to:
  /// **'Parameters'**
  String get assistantParametersTab;

  /// No description provided for @assistantDefaultsTab.
  ///
  /// In en, this message translates to:
  /// **'Defaults'**
  String get assistantDefaultsTab;

  /// No description provided for @assistantAddCustomParameter.
  ///
  /// In en, this message translates to:
  /// **'Add custom parameter'**
  String get assistantAddCustomParameter;

  /// No description provided for @assistantEditCustomParameter.
  ///
  /// In en, this message translates to:
  /// **'Edit custom parameter'**
  String get assistantEditCustomParameter;

  /// No description provided for @assistantParameterName.
  ///
  /// In en, this message translates to:
  /// **'Parameter name'**
  String get assistantParameterName;

  /// No description provided for @assistantParameterNameHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. top_k or provider.only'**
  String get assistantParameterNameHint;

  /// No description provided for @assistantParameterNameInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid parameter name (dot-separated segments cannot be empty)'**
  String get assistantParameterNameInvalid;

  /// No description provided for @assistantParameterType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get assistantParameterType;

  /// No description provided for @assistantValue.
  ///
  /// In en, this message translates to:
  /// **'Value'**
  String get assistantValue;

  /// No description provided for @assistantTrueFalseHint.
  ///
  /// In en, this message translates to:
  /// **'true or false'**
  String get assistantTrueFalseHint;

  /// No description provided for @assistantNumberHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a number'**
  String get assistantNumberHint;

  /// No description provided for @assistantJsonHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. {example}'**
  String assistantJsonHint(String example);

  /// No description provided for @assistantValueHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a value'**
  String get assistantValueHint;

  /// No description provided for @assistantCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get assistantCancel;

  /// No description provided for @assistantSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get assistantSave;

  /// No description provided for @assistantParamOverrideHelp.
  ///
  /// In en, this message translates to:
  /// **'When enabled, assistant parameters override model parameters; when disabled, model parameters are used.'**
  String get assistantParamOverrideHelp;

  /// No description provided for @assistantTemperature.
  ///
  /// In en, this message translates to:
  /// **'Temperature'**
  String get assistantTemperature;

  /// No description provided for @assistantMaxTokens.
  ///
  /// In en, this message translates to:
  /// **'Maximum tokens'**
  String get assistantMaxTokens;

  /// No description provided for @assistantMaxToolCalls.
  ///
  /// In en, this message translates to:
  /// **'Maximum tool calls'**
  String get assistantMaxToolCalls;

  /// No description provided for @assistantRounds.
  ///
  /// In en, this message translates to:
  /// **'{count} rounds'**
  String assistantRounds(String count);

  /// No description provided for @assistantUnlimited.
  ///
  /// In en, this message translates to:
  /// **'Unlimited'**
  String get assistantUnlimited;

  /// No description provided for @assistantStreamOutput.
  ///
  /// In en, this message translates to:
  /// **'Stream output'**
  String get assistantStreamOutput;

  /// No description provided for @assistantFrequencyPenalty.
  ///
  /// In en, this message translates to:
  /// **'Frequency penalty'**
  String get assistantFrequencyPenalty;

  /// No description provided for @assistantPresencePenalty.
  ///
  /// In en, this message translates to:
  /// **'Presence penalty'**
  String get assistantPresencePenalty;

  /// No description provided for @assistantRandomSeed.
  ///
  /// In en, this message translates to:
  /// **'Random seed'**
  String get assistantRandomSeed;

  /// No description provided for @assistantNotSet.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get assistantNotSet;

  /// No description provided for @assistantSeedValue.
  ///
  /// In en, this message translates to:
  /// **'Seed value'**
  String get assistantSeedValue;

  /// No description provided for @assistantIntegerSeedHint.
  ///
  /// In en, this message translates to:
  /// **'Enter an integer seed'**
  String get assistantIntegerSeedHint;

  /// No description provided for @assistantWebSearch.
  ///
  /// In en, this message translates to:
  /// **'Web search'**
  String get assistantWebSearch;

  /// No description provided for @assistantAddParameter.
  ///
  /// In en, this message translates to:
  /// **'Add parameter'**
  String get assistantAddParameter;

  /// No description provided for @assistantNoCustomParameters.
  ///
  /// In en, this message translates to:
  /// **'No custom parameters'**
  String get assistantNoCustomParameters;

  /// No description provided for @assistantRoundsLabel.
  ///
  /// In en, this message translates to:
  /// **'Rounds'**
  String get assistantRoundsLabel;

  /// No description provided for @modelCreateTitle.
  ///
  /// In en, this message translates to:
  /// **'Add model'**
  String get modelCreateTitle;

  /// No description provided for @modelEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit model'**
  String get modelEditTitle;

  /// No description provided for @modelDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard changes?'**
  String get modelDiscardTitle;

  /// No description provided for @modelDiscardBody.
  ///
  /// In en, this message translates to:
  /// **'You have unsaved changes. Discard them?'**
  String get modelDiscardBody;

  /// No description provided for @modelNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Model name'**
  String get modelNameLabel;

  /// No description provided for @modelNameHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a display name (optional)'**
  String get modelNameHint;

  /// No description provided for @modelIdLabel.
  ///
  /// In en, this message translates to:
  /// **'Model ID'**
  String get modelIdLabel;

  /// No description provided for @modelIdExample.
  ///
  /// In en, this message translates to:
  /// **'e.g. {id}'**
  String modelIdExample(String id);

  /// No description provided for @modelIdRequired.
  ///
  /// In en, this message translates to:
  /// **'Model ID is required.'**
  String get modelIdRequired;

  /// No description provided for @modelCustomParamRequired.
  ///
  /// In en, this message translates to:
  /// **'Custom parameter name and default value are required.'**
  String get modelCustomParamRequired;

  /// No description provided for @modelParamDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Parameter already exists: {name}'**
  String modelParamDuplicate(String name);

  /// No description provided for @modelParamReserved.
  ///
  /// In en, this message translates to:
  /// **'Reserved OCR parameter name: {name}'**
  String modelParamReserved(String name);

  /// No description provided for @modelParamName.
  ///
  /// In en, this message translates to:
  /// **'Parameter name'**
  String get modelParamName;

  /// No description provided for @modelParamDefaultValue.
  ///
  /// In en, this message translates to:
  /// **'Default parameter value'**
  String get modelParamDefaultValue;

  /// No description provided for @modelParamDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete parameter'**
  String get modelParamDelete;

  /// No description provided for @modelParamJsonInvalid.
  ///
  /// In en, this message translates to:
  /// **'Default value for parameter \"{name}\" is not valid JSON: {value}'**
  String modelParamJsonInvalid(String name, String value);

  /// No description provided for @modelAddParameter.
  ///
  /// In en, this message translates to:
  /// **'Add parameter'**
  String get modelAddParameter;

  /// No description provided for @modelNoCustomParams.
  ///
  /// In en, this message translates to:
  /// **'No custom parameters'**
  String get modelNoCustomParams;

  /// No description provided for @modelBasicSettings.
  ///
  /// In en, this message translates to:
  /// **'Basic settings'**
  String get modelBasicSettings;

  /// No description provided for @modelDiscardCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get modelDiscardCancel;

  /// No description provided for @modelSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get modelSave;

  /// No description provided for @modelUnsavedMaxTokens.
  ///
  /// In en, this message translates to:
  /// **'Maximum output tokens is enabled but has no value.'**
  String get modelUnsavedMaxTokens;

  /// No description provided for @modelMaxTokensPositive.
  ///
  /// In en, this message translates to:
  /// **'Maximum output tokens must be a positive integer.'**
  String get modelMaxTokensPositive;

  /// No description provided for @modelSeedInteger.
  ///
  /// In en, this message translates to:
  /// **'Random seed must be an integer.'**
  String get modelSeedInteger;

  /// No description provided for @modelContextLengthRequired.
  ///
  /// In en, this message translates to:
  /// **'Context length is required.'**
  String get modelContextLengthRequired;

  /// No description provided for @modelContextLengthPositive.
  ///
  /// In en, this message translates to:
  /// **'Context length must be a positive integer.'**
  String get modelContextLengthPositive;

  /// No description provided for @modelAsrLanguageCode.
  ///
  /// In en, this message translates to:
  /// **'Language code (Language)'**
  String get modelAsrLanguageCode;

  /// No description provided for @modelAsrLanguageHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. zh, en, ja'**
  String get modelAsrLanguageHint;

  /// No description provided for @modelAsrLanguageHelp.
  ///
  /// In en, this message translates to:
  /// **'ISO-639-1 language code; leave empty for automatic detection.'**
  String get modelAsrLanguageHelp;

  /// No description provided for @modelTemperature.
  ///
  /// In en, this message translates to:
  /// **'Temperature'**
  String get modelTemperature;

  /// No description provided for @modelTemperatureHelp.
  ///
  /// In en, this message translates to:
  /// **'Controls output randomness; a lower value is recommended.'**
  String get modelTemperatureHelp;

  /// No description provided for @modelAsrPrompt.
  ///
  /// In en, this message translates to:
  /// **'Prompt'**
  String get modelAsrPrompt;

  /// No description provided for @modelAsrPromptHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a context prompt (optional)'**
  String get modelAsrPromptHint;

  /// No description provided for @modelAsrPromptHelp.
  ///
  /// In en, this message translates to:
  /// **'Provide context to improve transcription accuracy, such as a list of specialist terms.'**
  String get modelAsrPromptHelp;

  /// No description provided for @modelAsrParams.
  ///
  /// In en, this message translates to:
  /// **'ASR parameters'**
  String get modelAsrParams;

  /// No description provided for @modelEnabledParamsHelp.
  ///
  /// In en, this message translates to:
  /// **'Enabled parameters are sent as defaults in API requests.'**
  String get modelEnabledParamsHelp;

  /// No description provided for @modelAsrResponseFormat.
  ///
  /// In en, this message translates to:
  /// **'Response format'**
  String get modelAsrResponseFormat;

  /// No description provided for @modelAsrResponseHelp.
  ///
  /// In en, this message translates to:
  /// **'Format of the returned transcription.'**
  String get modelAsrResponseHelp;

  /// No description provided for @modelAsrTimestampGranularity.
  ///
  /// In en, this message translates to:
  /// **'Timestamp granularity'**
  String get modelAsrTimestampGranularity;

  /// No description provided for @modelAsrVerboseHelp.
  ///
  /// In en, this message translates to:
  /// **'Available only when response_format is verbose_json.'**
  String get modelAsrVerboseHelp;

  /// No description provided for @modelNoTrim.
  ///
  /// In en, this message translates to:
  /// **'No trimming'**
  String get modelNoTrim;

  /// No description provided for @modelAudioTrimTitle.
  ///
  /// In en, this message translates to:
  /// **'Audio trimming'**
  String get modelAudioTrimTitle;

  /// No description provided for @modelAudioTrimHelp.
  ///
  /// In en, this message translates to:
  /// **'Choose how to trim the audio.'**
  String get modelAudioTrimHelp;

  /// No description provided for @modelDeleteTrimPreset.
  ///
  /// In en, this message translates to:
  /// **'Delete trim preset'**
  String get modelDeleteTrimPreset;

  /// No description provided for @modelDeleteTrimConfirmation.
  ///
  /// In en, this message translates to:
  /// **'Delete trim preset \"{name}\"?'**
  String modelDeleteTrimConfirmation(String name);

  /// No description provided for @modelAddTrimPreset.
  ///
  /// In en, this message translates to:
  /// **'Add custom trim'**
  String get modelAddTrimPreset;

  /// No description provided for @modelPlayTestAudio.
  ///
  /// In en, this message translates to:
  /// **'Play test audio'**
  String get modelPlayTestAudio;

  /// No description provided for @modelPlayingTestAudio.
  ///
  /// In en, this message translates to:
  /// **'Playing...'**
  String get modelPlayingTestAudio;

  /// No description provided for @modelParamExists.
  ///
  /// In en, this message translates to:
  /// **'Parameter already exists'**
  String get modelParamExists;

  /// No description provided for @asrModelIdExample.
  ///
  /// In en, this message translates to:
  /// **'e.g. whisper-1'**
  String get asrModelIdExample;

  /// No description provided for @asrPromptLabel.
  ///
  /// In en, this message translates to:
  /// **'Prompt'**
  String get asrPromptLabel;

  /// No description provided for @asrResponseFormatJson.
  ///
  /// In en, this message translates to:
  /// **'json – JSON'**
  String get asrResponseFormatJson;

  /// No description provided for @asrResponseFormatText.
  ///
  /// In en, this message translates to:
  /// **'text – Plain text'**
  String get asrResponseFormatText;

  /// No description provided for @asrResponseFormatSrt.
  ///
  /// In en, this message translates to:
  /// **'srt – Subtitles'**
  String get asrResponseFormatSrt;

  /// No description provided for @asrResponseFormatVtt.
  ///
  /// In en, this message translates to:
  /// **'vtt – Subtitles'**
  String get asrResponseFormatVtt;

  /// No description provided for @asrResponseFormatVerbose.
  ///
  /// In en, this message translates to:
  /// **'verbose_json – Detailed JSON (includes timestamps)'**
  String get asrResponseFormatVerbose;

  /// No description provided for @asrVerboseTimestampHelp.
  ///
  /// In en, this message translates to:
  /// **'Selecting verbose_json enables the timestamp granularity option below.'**
  String get asrVerboseTimestampHelp;

  /// No description provided for @asrTimestampSegment.
  ///
  /// In en, this message translates to:
  /// **'segment – Segment level'**
  String get asrTimestampSegment;

  /// No description provided for @asrTimestampWord.
  ///
  /// In en, this message translates to:
  /// **'word – Word level'**
  String get asrTimestampWord;

  /// No description provided for @asrWordTimestampHelp.
  ///
  /// In en, this message translates to:
  /// **'Word-level timestamps may be less accurate than segment-level timestamps.'**
  String get asrWordTimestampHelp;

  /// No description provided for @reasoningAddOptionValue.
  ///
  /// In en, this message translates to:
  /// **'Add option value'**
  String get reasoningAddOptionValue;

  /// No description provided for @reasoningEditOptionValue.
  ///
  /// In en, this message translates to:
  /// **'Edit option value'**
  String get reasoningEditOptionValue;

  /// No description provided for @reasoningOptionExample.
  ///
  /// In en, this message translates to:
  /// **'e.g. low, medium, high'**
  String get reasoningOptionExample;

  /// No description provided for @reasoningOptionSelectionHelp.
  ///
  /// In en, this message translates to:
  /// **'Tap a chip to select or clear it. Selected values are sent; drag to reorder. Provider values cannot be deleted, but can be hidden by clearing them.'**
  String get reasoningOptionSelectionHelp;

  /// No description provided for @reasoningAddOption.
  ///
  /// In en, this message translates to:
  /// **'Add option'**
  String get reasoningAddOption;

  /// No description provided for @reasoningCurrentProvider.
  ///
  /// In en, this message translates to:
  /// **'Current: provider'**
  String get reasoningCurrentProvider;

  /// No description provided for @reasoningCurrentModel.
  ///
  /// In en, this message translates to:
  /// **'Current: model custom'**
  String get reasoningCurrentModel;

  /// No description provided for @reasoningAddEffortValue.
  ///
  /// In en, this message translates to:
  /// **'Add reasoning effort value'**
  String get reasoningAddEffortValue;

  /// No description provided for @reasoningEffortExample.
  ///
  /// In en, this message translates to:
  /// **'e.g. max, ultra, deep'**
  String get reasoningEffortExample;

  /// No description provided for @reasoningAddToggle.
  ///
  /// In en, this message translates to:
  /// **'Add reasoning toggle'**
  String get reasoningAddToggle;

  /// No description provided for @reasoningToggle.
  ///
  /// In en, this message translates to:
  /// **'Reasoning toggle'**
  String get reasoningToggle;

  /// No description provided for @reasoningResetParameter.
  ///
  /// In en, this message translates to:
  /// **'Reset this parameter'**
  String get reasoningResetParameter;

  /// No description provided for @reasoningDisableToggle.
  ///
  /// In en, this message translates to:
  /// **'Disable reasoning toggle'**
  String get reasoningDisableToggle;

  /// No description provided for @reasoningEnableToggle.
  ///
  /// In en, this message translates to:
  /// **'Enable reasoning toggle'**
  String get reasoningEnableToggle;

  /// No description provided for @reasoningParameterNameSource.
  ///
  /// In en, this message translates to:
  /// **'Parameter name ({source})'**
  String reasoningParameterNameSource(String source);

  /// No description provided for @reasoningNameExample.
  ///
  /// In en, this message translates to:
  /// **'e.g. thinking.type, reasoning'**
  String get reasoningNameExample;

  /// No description provided for @reasoningBooleanHelp.
  ///
  /// In en, this message translates to:
  /// **'Boolean parameters need no value; the chat panel provides an on/off switch.'**
  String get reasoningBooleanHelp;

  /// No description provided for @reasoningOnValue.
  ///
  /// In en, this message translates to:
  /// **'Value when enabled'**
  String get reasoningOnValue;

  /// No description provided for @reasoningOnExample.
  ///
  /// In en, this message translates to:
  /// **'e.g. enabled, true'**
  String get reasoningOnExample;

  /// No description provided for @reasoningOffValue.
  ///
  /// In en, this message translates to:
  /// **'Value when disabled'**
  String get reasoningOffValue;

  /// No description provided for @reasoningOffExample.
  ///
  /// In en, this message translates to:
  /// **'e.g. disabled, false'**
  String get reasoningOffExample;

  /// No description provided for @reasoningToggleValuesHelp.
  ///
  /// In en, this message translates to:
  /// **'When enabled, sends “{onValue}”; when disabled, sends “{offValue}”.'**
  String reasoningToggleValuesHelp(String onValue, String offValue);

  /// No description provided for @reasoningAddEffort.
  ///
  /// In en, this message translates to:
  /// **'Add reasoning effort'**
  String get reasoningAddEffort;

  /// No description provided for @reasoningFillToggleFirst.
  ///
  /// In en, this message translates to:
  /// **'Complete the reasoning toggle first'**
  String get reasoningFillToggleFirst;

  /// No description provided for @reasoningFillToggleBeforeEffort.
  ///
  /// In en, this message translates to:
  /// **'Complete the reasoning toggle before configuring reasoning effort.'**
  String get reasoningFillToggleBeforeEffort;

  /// No description provided for @reasoningAddValue.
  ///
  /// In en, this message translates to:
  /// **'Add value'**
  String get reasoningAddValue;

  /// No description provided for @reasoningJsonValue.
  ///
  /// In en, this message translates to:
  /// **'JSON value'**
  String get reasoningJsonValue;

  /// No description provided for @reasoningJsonExample.
  ///
  /// In en, this message translates to:
  /// **'e.g. {example}'**
  String reasoningJsonExample(String example);

  /// No description provided for @reasoningSelectedChipHelp.
  ///
  /// In en, this message translates to:
  /// **'Tap a chip to select or clear it. Selected values appear in the chat reasoning panel; drag to reorder. Provider values cannot be deleted, but can be hidden.'**
  String get reasoningSelectedChipHelp;

  /// No description provided for @reasoningAddParameter.
  ///
  /// In en, this message translates to:
  /// **'Add reasoning parameter'**
  String get reasoningAddParameter;

  /// No description provided for @reasoningToggleIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Complete the reasoning toggle before configuring reasoning effort.'**
  String get reasoningToggleIncomplete;

  /// No description provided for @llmContextLength.
  ///
  /// In en, this message translates to:
  /// **'Context length'**
  String get llmContextLength;

  /// No description provided for @llmContextHint.
  ///
  /// In en, this message translates to:
  /// **'Enter context length'**
  String get llmContextHint;

  /// No description provided for @llmContextHelp.
  ///
  /// In en, this message translates to:
  /// **'Maximum context window size for the model (tokens).'**
  String get llmContextHelp;

  /// No description provided for @llmReasoningParams.
  ///
  /// In en, this message translates to:
  /// **'Reasoning parameters'**
  String get llmReasoningParams;

  /// No description provided for @llmReasoningHelp.
  ///
  /// In en, this message translates to:
  /// **'Configure reasoning parameters for chat. The reasoning toggle controls its parameter name and on/off values. Add reasoning effort values, reorder them, and select which values appear in the chat panel. Provider values are synchronized when this page opens. These settings control model parameter availability; the chat panel toggle is managed separately.'**
  String get llmReasoningHelp;

  /// No description provided for @llmAddReasoningParam.
  ///
  /// In en, this message translates to:
  /// **'Add reasoning parameter'**
  String get llmAddReasoningParam;

  /// No description provided for @llmCustomEndpointType.
  ///
  /// In en, this message translates to:
  /// **'Custom endpoint type'**
  String get llmCustomEndpointType;

  /// No description provided for @llmInheritEndpointType.
  ///
  /// In en, this message translates to:
  /// **'When disabled, use the endpoint type from provider settings.'**
  String get llmInheritEndpointType;

  /// No description provided for @llmEndpointType.
  ///
  /// In en, this message translates to:
  /// **'Endpoint type'**
  String get llmEndpointType;

  /// No description provided for @llmEndpointOpenAi.
  ///
  /// In en, this message translates to:
  /// **'OpenAI compatible (Chat Completions)'**
  String get llmEndpointOpenAi;

  /// No description provided for @llmEndpointAnthropic.
  ///
  /// In en, this message translates to:
  /// **'Anthropic format (Messages API)'**
  String get llmEndpointAnthropic;

  /// No description provided for @llmEndpointHelp.
  ///
  /// In en, this message translates to:
  /// **'The endpoint type must match the provider API URL. Changing it affects the format used for new conversations with this model.'**
  String get llmEndpointHelp;

  /// No description provided for @llmTopPHelp.
  ///
  /// In en, this message translates to:
  /// **'Nucleus sampling parameter; controls cumulative probability for word selection.'**
  String get llmTopPHelp;

  /// No description provided for @llmFrequencyPenaltyLabel.
  ///
  /// In en, this message translates to:
  /// **'Frequency penalty'**
  String get llmFrequencyPenaltyLabel;

  /// No description provided for @llmFrequencyPenaltyHelp.
  ///
  /// In en, this message translates to:
  /// **'Reduces repetition; negative values increase it.'**
  String get llmFrequencyPenaltyHelp;

  /// No description provided for @llmPresencePenaltyLabel.
  ///
  /// In en, this message translates to:
  /// **'Presence penalty'**
  String get llmPresencePenaltyLabel;

  /// No description provided for @llmPresencePenaltyHelp.
  ///
  /// In en, this message translates to:
  /// **'Encourages new topics; negative values encourage repetition.'**
  String get llmPresencePenaltyHelp;

  /// No description provided for @llmMaxTokensHint.
  ///
  /// In en, this message translates to:
  /// **'Optional, e.g. 4096'**
  String get llmMaxTokensHint;

  /// No description provided for @llmTokensPerResponse.
  ///
  /// In en, this message translates to:
  /// **'Maximum tokens generated per response.'**
  String get llmTokensPerResponse;

  /// No description provided for @llmSeedLabel.
  ///
  /// In en, this message translates to:
  /// **'Random seed (Seed)'**
  String get llmSeedLabel;

  /// No description provided for @llmSeedHint.
  ///
  /// In en, this message translates to:
  /// **'Optional, e.g. 42'**
  String get llmSeedHint;

  /// No description provided for @llmSeedHelp.
  ///
  /// In en, this message translates to:
  /// **'Setting this makes output reproducible.'**
  String get llmSeedHelp;

  /// No description provided for @llmInheritedCustomHelp.
  ///
  /// In en, this message translates to:
  /// **'Provider custom parameters are shown here and synchronized whenever this page opens.'**
  String get llmInheritedCustomHelp;

  /// No description provided for @llmBooleanParamHelp.
  ///
  /// In en, this message translates to:
  /// **'Boolean parameters do not need a value.'**
  String get llmBooleanParamHelp;

  /// No description provided for @modelContextReq.
  ///
  /// In en, this message translates to:
  /// **'Context length is required.'**
  String get modelContextReq;

  /// No description provided for @modelContextPositive.
  ///
  /// In en, this message translates to:
  /// **'Context length must be a positive integer.'**
  String get modelContextPositive;

  /// No description provided for @modelParamNameInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid parameter name (dot-separated segments cannot be empty): {name}'**
  String modelParamNameInvalid(String name);

  /// No description provided for @modelParamFinite.
  ///
  /// In en, this message translates to:
  /// **'Parameter \"{name}\" {valueLabel} must be a finite number: {value}'**
  String modelParamFinite(String name, String valueLabel, String value);

  /// No description provided for @modelReasoningIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Complete the reasoning toggle before enabling other reasoning parameters.'**
  String get modelReasoningIncomplete;

  /// No description provided for @modelReasoningOptionsRequired.
  ///
  /// In en, this message translates to:
  /// **'Add at least one option value to the reasoning parameter.'**
  String get modelReasoningOptionsRequired;

  /// No description provided for @modelReasoningError.
  ///
  /// In en, this message translates to:
  /// **'Reasoning parameter error: {error}'**
  String modelReasoningError(String error);

  /// No description provided for @modelReasoningDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Duplicate reasoning parameter: {name}'**
  String modelReasoningDuplicate(String name);

  /// No description provided for @modelReasoningCustomDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Reasoning and custom parameters share the name: {name}'**
  String modelReasoningCustomDuplicate(String name);

  /// No description provided for @modelSeedRequired.
  ///
  /// In en, this message translates to:
  /// **'Random seed is enabled but empty.'**
  String get modelSeedRequired;

  /// No description provided for @ocrParamsTitle.
  ///
  /// In en, this message translates to:
  /// **'OCR parameters'**
  String get ocrParamsTitle;

  /// No description provided for @ocrParamsHelp.
  ///
  /// In en, this message translates to:
  /// **'Uses the OpenAI-compatible vision Chat Completions format. Parameters below are optional; unset or disabled parameters are not sent. Add provider-specific parameters below if supported by its API.'**
  String get ocrParamsHelp;

  /// No description provided for @ocrRequestSizeOverride.
  ///
  /// In en, this message translates to:
  /// **'Request JSON size override'**
  String get ocrRequestSizeOverride;

  /// No description provided for @ocrInheritProvider.
  ///
  /// In en, this message translates to:
  /// **'Leave empty to inherit provider settings'**
  String get ocrInheritProvider;

  /// No description provided for @ocrBudgetDefault.
  ///
  /// In en, this message translates to:
  /// **'When empty, inherits provider settings; if the provider has no value, the default is 20 MiB.'**
  String get ocrBudgetDefault;

  /// No description provided for @ocrBudgetValue.
  ///
  /// In en, this message translates to:
  /// **'When empty, inherits provider settings ({size} MiB); if the provider has no value, the default is 20 MiB.'**
  String ocrBudgetValue(String size);

  /// No description provided for @audioTrimDirection.
  ///
  /// In en, this message translates to:
  /// **'Trim {direction} {seconds}s'**
  String audioTrimDirection(String direction, String seconds);

  /// No description provided for @audioTrimBeginning.
  ///
  /// In en, this message translates to:
  /// **'Trim the first {seconds}s'**
  String audioTrimBeginning(String seconds);

  /// No description provided for @audioTrimNone.
  ///
  /// In en, this message translates to:
  /// **'Do not trim audio'**
  String get audioTrimNone;

  /// No description provided for @trimNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Trim method name *'**
  String get trimNameLabel;

  /// No description provided for @trimNameHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. silence trimming'**
  String get trimNameHint;

  /// No description provided for @trimDurationLabel.
  ///
  /// In en, this message translates to:
  /// **'Trim duration (seconds) *'**
  String get trimDurationLabel;

  /// No description provided for @trimDurationHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. 0.123'**
  String get trimDurationHint;

  /// No description provided for @trimNameAndDurationRequired.
  ///
  /// In en, this message translates to:
  /// **'Name and duration are required.'**
  String get trimNameAndDurationRequired;

  /// No description provided for @trimDurationInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid positive duration.'**
  String get trimDurationInvalid;

  /// No description provided for @testAudioHostMissing.
  ///
  /// In en, this message translates to:
  /// **'Host is not configured.'**
  String get testAudioHostMissing;

  /// No description provided for @testAudioKeyMissing.
  ///
  /// In en, this message translates to:
  /// **'Key is not configured.'**
  String get testAudioKeyMissing;

  /// No description provided for @testAudioContentTypeError.
  ///
  /// In en, this message translates to:
  /// **'Response Content-Type is {contentType}, not audio.'**
  String testAudioContentTypeError(String contentType);

  /// No description provided for @testAudioEmpty.
  ///
  /// In en, this message translates to:
  /// **'The server returned empty audio data.'**
  String get testAudioEmpty;

  /// No description provided for @testAudioTimeoutConnection.
  ///
  /// In en, this message translates to:
  /// **'Connection timed out. Check your network. {details}'**
  String testAudioTimeoutConnection(String details);

  /// No description provided for @testAudioTimeoutReceive.
  ///
  /// In en, this message translates to:
  /// **'Receive timed out; the server responded too slowly. {details}'**
  String testAudioTimeoutReceive(String details);

  /// No description provided for @testAudioRequestCancelled.
  ///
  /// In en, this message translates to:
  /// **'Request cancelled. {details}'**
  String testAudioRequestCancelled(String details);

  /// No description provided for @testAudioNetworkError.
  ///
  /// In en, this message translates to:
  /// **'Network error: {message}'**
  String testAudioNetworkError(String message);

  /// No description provided for @testAudioNoBody.
  ///
  /// In en, this message translates to:
  /// **'No response body'**
  String get testAudioNoBody;

  /// No description provided for @testAudioCorsHelp.
  ///
  /// In en, this message translates to:
  /// **'Unable to connect to server. On web, this may be caused by CORS or an incorrect API URL. Check the provider API URL and whether the server allows cross-origin requests. {details}'**
  String testAudioCorsHelp(String details);

  /// No description provided for @trimModelNameHint.
  ///
  /// In en, this message translates to:
  /// **'A friendly name for display and identification, e.g. \"GPT-4o Mini TTS\". Use different names to distinguish models from the same provider.'**
  String get trimModelNameHint;

  /// No description provided for @trimModelIdHelp.
  ///
  /// In en, this message translates to:
  /// **'Unique identifier used in API calls, e.g. \"gpt-4o-mini-tts\". It must match the model ID provided by the vendor.'**
  String get trimModelIdHelp;

  /// No description provided for @ttsVoiceRangeTitle.
  ///
  /// In en, this message translates to:
  /// **'Volume range'**
  String get ttsVoiceRangeTitle;

  /// No description provided for @ttsMinVolume.
  ///
  /// In en, this message translates to:
  /// **'Minimum volume'**
  String get ttsMinVolume;

  /// No description provided for @ttsMaxVolume.
  ///
  /// In en, this message translates to:
  /// **'Maximum volume'**
  String get ttsMaxVolume;

  /// No description provided for @ttsSpeedRangeTitle.
  ///
  /// In en, this message translates to:
  /// **'Speed range'**
  String get ttsSpeedRangeTitle;

  /// No description provided for @ttsMinSpeed.
  ///
  /// In en, this message translates to:
  /// **'Minimum speed'**
  String get ttsMinSpeed;

  /// No description provided for @ttsMaxSpeed.
  ///
  /// In en, this message translates to:
  /// **'Maximum speed'**
  String get ttsMaxSpeed;

  /// No description provided for @ttsMaxAudioLength.
  ///
  /// In en, this message translates to:
  /// **'Maximum audio length per request *'**
  String get ttsMaxAudioLength;

  /// No description provided for @ttsAudioLengthHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. 1000'**
  String get ttsAudioLengthHint;

  /// No description provided for @ttsNoVoices.
  ///
  /// In en, this message translates to:
  /// **'No voices. Tap to edit.'**
  String get ttsNoVoices;

  /// No description provided for @ttsInstructionSupported.
  ///
  /// In en, this message translates to:
  /// **'Model supports the instruction parameter'**
  String get ttsInstructionSupported;

  /// No description provided for @ttsInstructionHelp.
  ///
  /// In en, this message translates to:
  /// **'When enabled, TTS requests can include instructions for tone, emotion, speaking speed, and more.'**
  String get ttsInstructionHelp;

  /// No description provided for @ttsStreamSupported.
  ///
  /// In en, this message translates to:
  /// **'Model supports streaming output'**
  String get ttsStreamSupported;

  /// No description provided for @ttsStreamHelp.
  ///
  /// In en, this message translates to:
  /// **'Enables this model for streaming scenarios. Confirm the model supports streaming before enabling.'**
  String get ttsStreamHelp;

  /// No description provided for @modelParamBooleanExpected.
  ///
  /// In en, this message translates to:
  /// **'Parameter “{name}” must be true or false: {value}'**
  String modelParamBooleanExpected(String name, String value);

  /// No description provided for @ttsMaxAudioLengthRequired.
  ///
  /// In en, this message translates to:
  /// **'Maximum audio length per request is required; enter a positive integer.'**
  String get ttsMaxAudioLengthRequired;

  /// No description provided for @asrLanguageExample.
  ///
  /// In en, this message translates to:
  /// **'e.g. zh, en, ja'**
  String get asrLanguageExample;

  /// No description provided for @llmReasoningFullHelp.
  ///
  /// In en, this message translates to:
  /// **'The reasoning toggle controls whether reasoning is sent and lets you define the parameter name and on/off values. There is one reasoning-effort parameter. Select values and drag to reorder them; selected values appear in the chat reasoning panel. Add other reasoning parameters below. Parameter names support dot notation such as thinking.type, which becomes a nested JSON object. Provider reasoning parameters synchronize when this page opens. The switches here control model parameters; the chat reasoning toggle is separate.'**
  String get llmReasoningFullHelp;

  /// No description provided for @llmTemperatureHelp.
  ///
  /// In en, this message translates to:
  /// **'Controls output randomness; higher values are more creative.'**
  String get llmTemperatureHelp;

  /// No description provided for @llmBooleanValueHelp.
  ///
  /// In en, this message translates to:
  /// **'Boolean parameters do not need a value.'**
  String get llmBooleanValueHelp;

  /// No description provided for @reasoningDisableEffort.
  ///
  /// In en, this message translates to:
  /// **'Disable reasoning effort'**
  String get reasoningDisableEffort;

  /// No description provided for @reasoningEnableEffort.
  ///
  /// In en, this message translates to:
  /// **'Enable reasoning effort'**
  String get reasoningEnableEffort;

  /// No description provided for @ocrJsonSizePositive.
  ///
  /// In en, this message translates to:
  /// **'Request JSON size must be a positive MiB value.'**
  String get ocrJsonSizePositive;

  /// No description provided for @ttsRangeInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter numeric minimum and maximum values for each range; the minimum must not exceed the maximum.'**
  String get ttsRangeInvalid;

  /// No description provided for @ttsRangePair.
  ///
  /// In en, this message translates to:
  /// **'Enter both the minimum and maximum {kind}, or leave both empty.'**
  String ttsRangePair(String kind);

  /// No description provided for @ttsEditTrimTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit custom trim'**
  String get ttsEditTrimTitle;

  /// No description provided for @ttsVoicesCount.
  ///
  /// In en, this message translates to:
  /// **'Voices ({count})'**
  String ttsVoicesCount(String count);

  /// No description provided for @ttsRequestFormatExample.
  ///
  /// In en, this message translates to:
  /// **'Generated in the request format: {syntax}'**
  String ttsRequestFormatExample(String syntax);

  /// No description provided for @mcpServerNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Please enter an MCP server name.'**
  String get mcpServerNameRequired;

  /// No description provided for @mcpStdioCommandRequired.
  ///
  /// In en, this message translates to:
  /// **'stdio mode requires a command.'**
  String get mcpStdioCommandRequired;

  /// No description provided for @mcpSseUrlRequired.
  ///
  /// In en, this message translates to:
  /// **'SSE mode requires a URL.'**
  String get mcpSseUrlRequired;

  /// No description provided for @mcpEditServerTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit MCP server'**
  String get mcpEditServerTitle;

  /// No description provided for @mcpCreateServerTitle.
  ///
  /// In en, this message translates to:
  /// **'New MCP server'**
  String get mcpCreateServerTitle;

  /// No description provided for @mcpUnsavedChangesTitle.
  ///
  /// In en, this message translates to:
  /// **'Unsaved changes'**
  String get mcpUnsavedChangesTitle;

  /// No description provided for @mcpUnsavedChangesConfirm.
  ///
  /// In en, this message translates to:
  /// **'You have unsaved changes. Discard them?'**
  String get mcpUnsavedChangesConfirm;

  /// No description provided for @mcpTransportType.
  ///
  /// In en, this message translates to:
  /// **'Transport type'**
  String get mcpTransportType;

  /// No description provided for @mcpServerName.
  ///
  /// In en, this message translates to:
  /// **'Server name'**
  String get mcpServerName;

  /// No description provided for @mcpServerNameHint.
  ///
  /// In en, this message translates to:
  /// **'Enter an MCP server name'**
  String get mcpServerNameHint;

  /// No description provided for @mcpCommand.
  ///
  /// In en, this message translates to:
  /// **'Command'**
  String get mcpCommand;

  /// No description provided for @mcpCommandExample.
  ///
  /// In en, this message translates to:
  /// **'Example: npx'**
  String get mcpCommandExample;

  /// No description provided for @mcpArguments.
  ///
  /// In en, this message translates to:
  /// **'Arguments'**
  String get mcpArguments;

  /// No description provided for @mcpArgumentsHint.
  ///
  /// In en, this message translates to:
  /// **'Separate arguments with commas, for example: -y, @modelcontextprotocol/server-filesystem, /tmp'**
  String get mcpArgumentsHint;

  /// No description provided for @mcpSseUrlExample.
  ///
  /// In en, this message translates to:
  /// **'Example: http://localhost:3001/sse'**
  String get mcpSseUrlExample;

  /// No description provided for @mcpApiKey.
  ///
  /// In en, this message translates to:
  /// **'API key'**
  String get mcpApiKey;

  /// No description provided for @mcpApiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Enter an API key (optional)'**
  String get mcpApiKeyHint;

  /// No description provided for @mcpShowKey.
  ///
  /// In en, this message translates to:
  /// **'Show key'**
  String get mcpShowKey;

  /// No description provided for @mcpHideKey.
  ///
  /// In en, this message translates to:
  /// **'Hide key'**
  String get mcpHideKey;

  /// No description provided for @mcpDescriptionHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a description for this MCP server (optional)'**
  String get mcpDescriptionHint;

  /// No description provided for @mcpStdioDescription.
  ///
  /// In en, this message translates to:
  /// **'stdio starts a local child process as an MCP server and communicates through standard input/output. Recommended for local tools.'**
  String get mcpStdioDescription;

  /// No description provided for @mcpSseDescription.
  ///
  /// In en, this message translates to:
  /// **'SSE connects to a remote MCP server over HTTP SSE. Recommended for remote services.'**
  String get mcpSseDescription;

  /// No description provided for @mcpLocalStdio.
  ///
  /// In en, this message translates to:
  /// **'Local (stdio)'**
  String get mcpLocalStdio;

  /// No description provided for @mcpRemoteSse.
  ///
  /// In en, this message translates to:
  /// **'Remote (SSE)'**
  String get mcpRemoteSse;

  /// No description provided for @mcpSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get mcpSaving;

  /// No description provided for @providerTestSafetyNote.
  ///
  /// In en, this message translates to:
  /// **'This test sends a real request to the selected service. MCP only calls the read-only tools/list method; HTTP and web search run one query. Todo reads the list by default; to protect current data, omit the todos parameter or set it to null.'**
  String get providerTestSafetyNote;

  /// No description provided for @providerDeleteConfigTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete configuration'**
  String get providerDeleteConfigTitle;

  /// No description provided for @providerDeleteConfigConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this provider configuration and all of its models?'**
  String get providerDeleteConfigConfirm;

  /// No description provided for @providerCreateGroup.
  ///
  /// In en, this message translates to:
  /// **'New group'**
  String get providerCreateGroup;

  /// No description provided for @providerEditGroup.
  ///
  /// In en, this message translates to:
  /// **'Edit group'**
  String get providerEditGroup;

  /// No description provided for @providerGroupName.
  ///
  /// In en, this message translates to:
  /// **'Group name'**
  String get providerGroupName;

  /// No description provided for @providerGroupNameExists.
  ///
  /// In en, this message translates to:
  /// **'A group with this name already exists.'**
  String get providerGroupNameExists;

  /// No description provided for @providerDeleteGroup.
  ///
  /// In en, this message translates to:
  /// **'Delete group'**
  String get providerDeleteGroup;

  /// No description provided for @providerDeleteGroupConfirm.
  ///
  /// In en, this message translates to:
  /// **'Deleting “{groupName}” will move its configurations to “Other MCP services”.'**
  String providerDeleteGroupConfirm(String groupName);

  /// No description provided for @providerMoveToGroup.
  ///
  /// In en, this message translates to:
  /// **'Move to group'**
  String get providerMoveToGroup;

  /// No description provided for @providerUnnamed.
  ///
  /// In en, this message translates to:
  /// **'(Unnamed)'**
  String get providerUnnamed;

  /// No description provided for @providerHttpSearch.
  ///
  /// In en, this message translates to:
  /// **'HTTP search'**
  String get providerHttpSearch;

  /// No description provided for @providerHttpToolSubtitle.
  ///
  /// In en, this message translates to:
  /// **'HTTP tool: {url}'**
  String providerHttpToolSubtitle(String url);

  /// No description provided for @providerLocalStdioSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Local (stdio): {command}'**
  String providerLocalStdioSubtitle(String command);

  /// No description provided for @providerRemoteSseSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Remote (SSE): {url}'**
  String providerRemoteSseSubtitle(String url);

  /// No description provided for @providerServices.
  ///
  /// In en, this message translates to:
  /// **'Service configurations'**
  String get providerServices;

  /// No description provided for @providerServicesDescription.
  ///
  /// In en, this message translates to:
  /// **'Manage remote connections, local stdio, and HTTP search by group'**
  String get providerServicesDescription;

  /// No description provided for @providerCreateGroupAction.
  ///
  /// In en, this message translates to:
  /// **'New group'**
  String get providerCreateGroupAction;

  /// No description provided for @providerGroupEmpty.
  ///
  /// In en, this message translates to:
  /// **'This group has no configurations. Select “Add” to add an item.'**
  String get providerGroupEmpty;

  /// No description provided for @providerBuiltinTools.
  ///
  /// In en, this message translates to:
  /// **'Built-in tools'**
  String get providerBuiltinTools;

  /// No description provided for @providerBuiltinToolsDescription.
  ///
  /// In en, this message translates to:
  /// **'Stroom-provided local tool interfaces. Web search is listed in its service group.'**
  String get providerBuiltinToolsDescription;

  /// No description provided for @providerBuiltinToolInterface.
  ///
  /// In en, this message translates to:
  /// **'Built-in tool interface'**
  String get providerBuiltinToolInterface;

  /// No description provided for @providerViewInterface.
  ///
  /// In en, this message translates to:
  /// **'View interface'**
  String get providerViewInterface;

  /// No description provided for @providerConfigTitle.
  ///
  /// In en, this message translates to:
  /// **'Configuration'**
  String get providerConfigTitle;

  /// No description provided for @providerNotFound.
  ///
  /// In en, this message translates to:
  /// **'Provider not found'**
  String get providerNotFound;

  /// No description provided for @providerConfigurationHeading.
  ///
  /// In en, this message translates to:
  /// **'Provider configuration'**
  String get providerConfigurationHeading;

  /// No description provided for @providerBuiltinWebSearchEmpty.
  ///
  /// In en, this message translates to:
  /// **'Built-in web search supports Google, Bing, and Baidu. Its model tool name is web_search.'**
  String get providerBuiltinWebSearchEmpty;

  /// No description provided for @providerNoConfigsAdd.
  ///
  /// In en, this message translates to:
  /// **'No provider configurations yet. Select “Add” to create one.'**
  String get providerNoConfigsAdd;

  /// No description provided for @providerNoHost.
  ///
  /// In en, this message translates to:
  /// **'(Host not set)'**
  String get providerNoHost;

  /// No description provided for @providerServicesAndTools.
  ///
  /// In en, this message translates to:
  /// **'Services and tools'**
  String get providerServicesAndTools;

  /// No description provided for @providerManageServicesDescription.
  ///
  /// In en, this message translates to:
  /// **'Manage MCP servers, HTTP search, and Stroom built-in tools.'**
  String get providerManageServicesDescription;

  /// No description provided for @providerNoServices.
  ///
  /// In en, this message translates to:
  /// **'No service configurations yet'**
  String get providerNoServices;

  /// No description provided for @providerAddServiceDescription.
  ///
  /// In en, this message translates to:
  /// **'Add an MCP service or HTTP search interface to use it in assistants.'**
  String get providerAddServiceDescription;

  /// No description provided for @providerAddService.
  ///
  /// In en, this message translates to:
  /// **'Add service'**
  String get providerAddService;

  /// No description provided for @providerBuiltinBadge.
  ///
  /// In en, this message translates to:
  /// **'Built-in'**
  String get providerBuiltinBadge;

  /// No description provided for @providerBuiltinTtsName.
  ///
  /// In en, this message translates to:
  /// **'TTS (Text to Speech)'**
  String get providerBuiltinTtsName;

  /// No description provided for @providerBuiltinLlmName.
  ///
  /// In en, this message translates to:
  /// **'LLM (Large Language Model)'**
  String get providerBuiltinLlmName;

  /// No description provided for @providerBuiltinOcrName.
  ///
  /// In en, this message translates to:
  /// **'OCR (Optical Character Recognition)'**
  String get providerBuiltinOcrName;

  /// No description provided for @providerBuiltinAsrName.
  ///
  /// In en, this message translates to:
  /// **'STT (Speech to Text)'**
  String get providerBuiltinAsrName;

  /// No description provided for @providerBuiltinMcpName.
  ///
  /// In en, this message translates to:
  /// **'MCP (Model Context Protocol)'**
  String get providerBuiltinMcpName;

  /// No description provided for @providerBuiltinSearchGroupName.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get providerBuiltinSearchGroupName;

  /// No description provided for @providerBuiltinMcpServicesGroupName.
  ///
  /// In en, this message translates to:
  /// **'Other MCP Services'**
  String get providerBuiltinMcpServicesGroupName;

  /// No description provided for @providerConnectivityTest.
  ///
  /// In en, this message translates to:
  /// **'Connectivity test'**
  String get providerConnectivityTest;

  /// No description provided for @providerMoveGroupTooltip.
  ///
  /// In en, this message translates to:
  /// **'Move to group'**
  String get providerMoveGroupTooltip;

  /// No description provided for @providerDeleteTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete configuration'**
  String get providerDeleteTooltip;

  /// No description provided for @providerGroupItemCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No items} one{# item} other{# items}}'**
  String providerGroupItemCount(num count);

  /// No description provided for @providerGroupActions.
  ///
  /// In en, this message translates to:
  /// **'Group actions'**
  String get providerGroupActions;

  /// No description provided for @providerEditGroupAction.
  ///
  /// In en, this message translates to:
  /// **'Edit group'**
  String get providerEditGroupAction;

  /// No description provided for @providerDeleteGroupAction.
  ///
  /// In en, this message translates to:
  /// **'Delete group'**
  String get providerDeleteGroupAction;

  /// No description provided for @providerAddItem.
  ///
  /// In en, this message translates to:
  /// **'Add item'**
  String get providerAddItem;

  /// No description provided for @providerMcpMasterLabel.
  ///
  /// In en, this message translates to:
  /// **'MCP servers'**
  String get providerMcpMasterLabel;

  /// No description provided for @providerMcpMasterDescription.
  ///
  /// In en, this message translates to:
  /// **'Controls whether MCP servers and built-in search tools are available in assistants and chats.'**
  String get providerMcpMasterDescription;

  /// No description provided for @providerEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get providerEnabled;

  /// No description provided for @providerDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get providerDisabled;

  /// No description provided for @providerEditSettings.
  ///
  /// In en, this message translates to:
  /// **'Edit provider settings'**
  String get providerEditSettings;

  /// No description provided for @providerModelList.
  ///
  /// In en, this message translates to:
  /// **'Models'**
  String get providerModelList;

  /// No description provided for @providerNoModels.
  ///
  /// In en, this message translates to:
  /// **'No models yet'**
  String get providerNoModels;

  /// No description provided for @providerDeleteModel.
  ///
  /// In en, this message translates to:
  /// **'Delete model'**
  String get providerDeleteModel;

  /// No description provided for @providerDeleteModelConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete this model?'**
  String get providerDeleteModelConfirm;

  /// No description provided for @providerEditConfig.
  ///
  /// In en, this message translates to:
  /// **'Edit configuration'**
  String get providerEditConfig;

  /// No description provided for @providerCreateNamedConfig.
  ///
  /// In en, this message translates to:
  /// **'New {entryName} configuration'**
  String providerCreateNamedConfig(String entryName);

  /// No description provided for @toolHttpSearchType.
  ///
  /// In en, this message translates to:
  /// **'Connection type: HTTP search'**
  String get toolHttpSearchType;

  /// No description provided for @toolInterface.
  ///
  /// In en, this message translates to:
  /// **'Tool interface: {name}'**
  String toolInterface(String name);

  /// No description provided for @toolParameterDefinitions.
  ///
  /// In en, this message translates to:
  /// **'Parameter definitions'**
  String get toolParameterDefinitions;

  /// No description provided for @toolHttpAddress.
  ///
  /// In en, this message translates to:
  /// **'HTTP endpoint URL'**
  String get toolHttpAddress;

  /// No description provided for @toolInvalidHttpUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid HTTP or HTTPS URL.'**
  String get toolInvalidHttpUrl;

  /// No description provided for @toolBuiltinType.
  ///
  /// In en, this message translates to:
  /// **'Connection type: Stroom built-in tool'**
  String get toolBuiltinType;

  /// No description provided for @toolBuiltinEnableHelp.
  ///
  /// In en, this message translates to:
  /// **'Enable this tool for an assistant in that assistant’s default tool settings.'**
  String get toolBuiltinEnableHelp;

  /// No description provided for @mcpSseUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'SSE URL'**
  String get mcpSseUrlLabel;

  /// No description provided for @mcpUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'URL'**
  String get mcpUrlLabel;

  /// No description provided for @providerModelId.
  ///
  /// In en, this message translates to:
  /// **'Model ID: {modelId}'**
  String providerModelId(String modelId);

  /// No description provided for @providerValueNotSet.
  ///
  /// In en, this message translates to:
  /// **'(Not set)'**
  String get providerValueNotSet;

  /// No description provided for @providerApiKeyInputHint.
  ///
  /// In en, this message translates to:
  /// **'Enter an API key'**
  String get providerApiKeyInputHint;

  /// No description provided for @providerSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Provider configuration'**
  String get providerSettingsTitle;

  /// No description provided for @providerBasicInfoTab.
  ///
  /// In en, this message translates to:
  /// **'Basic information'**
  String get providerBasicInfoTab;

  /// No description provided for @providerParameterSettingsTab.
  ///
  /// In en, this message translates to:
  /// **'Parameter settings'**
  String get providerParameterSettingsTab;

  /// No description provided for @providerOptionValuesReorderHelp.
  ///
  /// In en, this message translates to:
  /// **'Option values (hold the handle to drag and reorder)'**
  String get providerOptionValuesReorderHelp;

  /// No description provided for @providerOptionIndexLabel.
  ///
  /// In en, this message translates to:
  /// **'Option {index}'**
  String providerOptionIndexLabel(String index);

  /// No description provided for @providerOptionExampleHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. {example}'**
  String providerOptionExampleHint(String example);

  /// No description provided for @providerDeleteOptionTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete option'**
  String get providerDeleteOptionTooltip;

  /// No description provided for @providerAddOption.
  ///
  /// In en, this message translates to:
  /// **'Add option'**
  String get providerAddOption;

  /// No description provided for @providerAddCustomParam.
  ///
  /// In en, this message translates to:
  /// **'Add parameter'**
  String get providerAddCustomParam;

  /// No description provided for @providerNoCustomParams.
  ///
  /// In en, this message translates to:
  /// **'No custom parameters yet'**
  String get providerNoCustomParams;

  /// No description provided for @providerParamNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Parameter name'**
  String get providerParamNameLabel;

  /// No description provided for @providerParamDefaultValueLabel.
  ///
  /// In en, this message translates to:
  /// **'Default parameter value'**
  String get providerParamDefaultValueLabel;

  /// No description provided for @providerBooleanParamNoValue.
  ///
  /// In en, this message translates to:
  /// **'Boolean parameters do not need a value. The chat panel provides an on/off toggle.'**
  String get providerBooleanParamNoValue;

  /// No description provided for @providerReasoningParamsHeading.
  ///
  /// In en, this message translates to:
  /// **'Reasoning parameters'**
  String get providerReasoningParamsHeading;

  /// No description provided for @providerReasoningSettingsHelp.
  ///
  /// In en, this message translates to:
  /// **'The reasoning toggle turns reasoning on or off in chat; you choose its parameter name and on/off values. You can configure one reasoning effort parameter with a required name and optional choices. If you enter only a name, the model configuration can provide the values. Use the buttons below to add other reasoning parameters. Parameter names support dot nesting, for example {parameterName} expands to {jsonExample}.'**
  String providerReasoningSettingsHelp(
    String parameterName,
    String jsonExample,
  );

  /// No description provided for @providerAddReasoningParam.
  ///
  /// In en, this message translates to:
  /// **'Add reasoning parameter'**
  String get providerAddReasoningParam;

  /// No description provided for @providerAddReasoningToggle.
  ///
  /// In en, this message translates to:
  /// **'Add reasoning toggle'**
  String get providerAddReasoningToggle;

  /// No description provided for @providerReasoningToggle.
  ///
  /// In en, this message translates to:
  /// **'Reasoning toggle'**
  String get providerReasoningToggle;

  /// No description provided for @providerDeleteReasoningToggle.
  ///
  /// In en, this message translates to:
  /// **'Delete reasoning toggle'**
  String get providerDeleteReasoningToggle;

  /// No description provided for @providerParamNameHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. {examples}'**
  String providerParamNameHint(String examples);

  /// No description provided for @providerReasoningBooleanHelp.
  ///
  /// In en, this message translates to:
  /// **'Boolean parameters do not need a value. The chat panel provides an on/off toggle.'**
  String get providerReasoningBooleanHelp;

  /// No description provided for @providerToggleOnValueLabel.
  ///
  /// In en, this message translates to:
  /// **'On value'**
  String get providerToggleOnValueLabel;

  /// No description provided for @providerToggleOffValueLabel.
  ///
  /// In en, this message translates to:
  /// **'Off value'**
  String get providerToggleOffValueLabel;

  /// No description provided for @providerReasoningToggleSummary.
  ///
  /// In en, this message translates to:
  /// **'When reasoning is on, send “{onValue}”; when it is off, send “{offValue}”.'**
  String providerReasoningToggleSummary(String onValue, String offValue);

  /// No description provided for @providerAddReasoningEffort.
  ///
  /// In en, this message translates to:
  /// **'Add reasoning effort'**
  String get providerAddReasoningEffort;

  /// No description provided for @providerDeleteReasoningEffort.
  ///
  /// In en, this message translates to:
  /// **'Delete reasoning effort parameter'**
  String get providerDeleteReasoningEffort;

  /// No description provided for @providerReasoningEffortLockedHint.
  ///
  /// In en, this message translates to:
  /// **'Complete the reasoning toggle before configuring reasoning effort.'**
  String get providerReasoningEffortLockedHint;

  /// No description provided for @providerJsonValueLabel.
  ///
  /// In en, this message translates to:
  /// **'JSON value'**
  String get providerJsonValueLabel;

  /// No description provided for @providerReasoningOptionsHelp.
  ///
  /// In en, this message translates to:
  /// **'Option values (optional; if only the parameter name is entered, the model configuration supplies the value). Hold the handle to drag and reorder.'**
  String get providerReasoningOptionsHelp;

  /// No description provided for @providerParamNameNestedLabel.
  ///
  /// In en, this message translates to:
  /// **'Parameter name (supports dot nesting)'**
  String get providerParamNameNestedLabel;

  /// No description provided for @providerToggleEffortPrerequisite.
  ///
  /// In en, this message translates to:
  /// **'Complete the reasoning toggle before configuring reasoning effort.'**
  String get providerToggleEffortPrerequisite;

  /// No description provided for @providerToggleRequiredHint.
  ///
  /// In en, this message translates to:
  /// **'Complete the reasoning toggle first.'**
  String get providerToggleRequiredHint;

  /// No description provided for @providerDeleteCustomParam.
  ///
  /// In en, this message translates to:
  /// **'Delete parameter'**
  String get providerDeleteCustomParam;

  /// No description provided for @modelSaveSuccess.
  ///
  /// In en, this message translates to:
  /// **'Model saved'**
  String get modelSaveSuccess;

  /// No description provided for @modelSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get modelSaving;

  /// No description provided for @modelOriginalError.
  ///
  /// In en, this message translates to:
  /// **'Original error: {error}'**
  String modelOriginalError(String error);

  /// No description provided for @paramTypeStringLabel.
  ///
  /// In en, this message translates to:
  /// **'String'**
  String get paramTypeStringLabel;

  /// No description provided for @paramTypeNumberLabel.
  ///
  /// In en, this message translates to:
  /// **'Number'**
  String get paramTypeNumberLabel;

  /// No description provided for @paramTypeBooleanLabel.
  ///
  /// In en, this message translates to:
  /// **'Boolean'**
  String get paramTypeBooleanLabel;

  /// No description provided for @paramTypeJsonLabel.
  ///
  /// In en, this message translates to:
  /// **'JSON'**
  String get paramTypeJsonLabel;

  /// No description provided for @ocrConfigUnsupportedParamType.
  ///
  /// In en, this message translates to:
  /// **'Unsupported type: {type}'**
  String ocrConfigUnsupportedParamType(String type);

  /// No description provided for @ocrConfigUnsupportedParamSaveError.
  ///
  /// In en, this message translates to:
  /// **'Parameter “{name}” uses unsupported type “{type}”. Replace it with a supported type or remove the parameter before saving.'**
  String ocrConfigUnsupportedParamSaveError(String name, String type);

  /// No description provided for @paramTypeStringHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. cheerful'**
  String get paramTypeStringHint;

  /// No description provided for @paramTypeNumberHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. 0.8'**
  String get paramTypeNumberHint;

  /// No description provided for @paramTypeBooleanHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. true'**
  String get paramTypeBooleanHint;

  /// No description provided for @paramTypeJsonHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. '**
  String get paramTypeJsonHint;

  /// No description provided for @ankiPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Anki flashcards'**
  String get ankiPageTitle;

  /// No description provided for @ankiStatsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Study statistics'**
  String get ankiStatsTooltip;

  /// No description provided for @ankiBrowseCardsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Browse cards'**
  String get ankiBrowseCardsTooltip;

  /// No description provided for @ankiStatsTotalCards.
  ///
  /// In en, this message translates to:
  /// **'Total cards'**
  String get ankiStatsTotalCards;

  /// No description provided for @ankiStatsNewCards.
  ///
  /// In en, this message translates to:
  /// **'New cards'**
  String get ankiStatsNewCards;

  /// No description provided for @ankiStatsLearning.
  ///
  /// In en, this message translates to:
  /// **'Learning'**
  String get ankiStatsLearning;

  /// No description provided for @ankiStatsDueForReview.
  ///
  /// In en, this message translates to:
  /// **'Due for review'**
  String get ankiStatsDueForReview;

  /// No description provided for @ankiStatsReviewHistory.
  ///
  /// In en, this message translates to:
  /// **'Review history'**
  String get ankiStatsReviewHistory;

  /// No description provided for @ankiStatsLearningProgress.
  ///
  /// In en, this message translates to:
  /// **'Study progress'**
  String get ankiStatsLearningProgress;

  /// No description provided for @ankiStatsReviewRate.
  ///
  /// In en, this message translates to:
  /// **'Review rate'**
  String get ankiStatsReviewRate;

  /// No description provided for @ankiBrowserSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search cards...'**
  String get ankiBrowserSearchHint;

  /// No description provided for @ankiBrowserEmpty.
  ///
  /// In en, this message translates to:
  /// **'No cards'**
  String get ankiBrowserEmpty;

  /// No description provided for @ankiCardBrowserLoadError.
  ///
  /// In en, this message translates to:
  /// **'Failed to load cards: {error}'**
  String ankiCardBrowserLoadError(String error);

  /// No description provided for @ankiSyncTooltip.
  ///
  /// In en, this message translates to:
  /// **'AnkiWeb sync'**
  String get ankiSyncTooltip;

  /// No description provided for @ankiNewDeckTooltip.
  ///
  /// In en, this message translates to:
  /// **'New deck'**
  String get ankiNewDeckTooltip;

  /// No description provided for @ankiDeckLoadError.
  ///
  /// In en, this message translates to:
  /// **'Failed to load decks: {error}'**
  String ankiDeckLoadError(String error);

  /// No description provided for @ankiEmptyDecksTitle.
  ///
  /// In en, this message translates to:
  /// **'No decks yet'**
  String get ankiEmptyDecksTitle;

  /// No description provided for @ankiEmptyDecksDescription.
  ///
  /// In en, this message translates to:
  /// **'Create a deck to start studying'**
  String get ankiEmptyDecksDescription;

  /// No description provided for @ankiNewDeckTitle.
  ///
  /// In en, this message translates to:
  /// **'New deck'**
  String get ankiNewDeckTitle;

  /// No description provided for @ankiDeckNameHint.
  ///
  /// In en, this message translates to:
  /// **'Deck name'**
  String get ankiDeckNameHint;

  /// No description provided for @ankiCreateDeck.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get ankiCreateDeck;

  /// No description provided for @ankiRenameDeck.
  ///
  /// In en, this message translates to:
  /// **'Rename deck'**
  String get ankiRenameDeck;

  /// No description provided for @ankiConfirm.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get ankiConfirm;

  /// No description provided for @ankiDeleteDeckTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete deck'**
  String get ankiDeleteDeckTitle;

  /// No description provided for @ankiDeleteDeckConfirmation.
  ///
  /// In en, this message translates to:
  /// **'Delete “{deckName}” and all its cards?'**
  String ankiDeleteDeckConfirmation(String deckName);

  /// No description provided for @ankiAddCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Add card'**
  String get ankiAddCardTitle;

  /// No description provided for @ankiNoteTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'Note type'**
  String get ankiNoteTypeLabel;

  /// No description provided for @ankiClozeTextHint.
  ///
  /// In en, this message translates to:
  /// **'Text (mark deletions with {clozeSyntax})'**
  String ankiClozeTextHint(String clozeSyntax);

  /// No description provided for @ankiFrontQuestionHint.
  ///
  /// In en, this message translates to:
  /// **'Front (question)'**
  String get ankiFrontQuestionHint;

  /// No description provided for @ankiBackExtraLabel.
  ///
  /// In en, this message translates to:
  /// **'Back / extra'**
  String get ankiBackExtraLabel;

  /// No description provided for @ankiTagsLabel.
  ///
  /// In en, this message translates to:
  /// **'Tags (separated by spaces)'**
  String get ankiTagsLabel;

  /// No description provided for @ankiTagsHint.
  ///
  /// In en, this message translates to:
  /// **'Example: math physics'**
  String get ankiTagsHint;

  /// No description provided for @ankiAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get ankiAdd;

  /// No description provided for @ankiStatNew.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get ankiStatNew;

  /// No description provided for @ankiStatLearning.
  ///
  /// In en, this message translates to:
  /// **'Learning'**
  String get ankiStatLearning;

  /// No description provided for @ankiStatReview.
  ///
  /// In en, this message translates to:
  /// **'Review'**
  String get ankiStatReview;

  /// No description provided for @ankiAddCardAction.
  ///
  /// In en, this message translates to:
  /// **'Add card'**
  String get ankiAddCardAction;

  /// No description provided for @ankiRenameAction.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get ankiRenameAction;

  /// No description provided for @ankiDeleteAction.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get ankiDeleteAction;

  /// No description provided for @ankiNoCardContent.
  ///
  /// In en, this message translates to:
  /// **'No card content'**
  String get ankiNoCardContent;

  /// No description provided for @ankiStudy.
  ///
  /// In en, this message translates to:
  /// **'Study'**
  String get ankiStudy;

  /// No description provided for @ankiWhiteboardTooltip.
  ///
  /// In en, this message translates to:
  /// **'Whiteboard'**
  String get ankiWhiteboardTooltip;

  /// No description provided for @ankiFrontLabel.
  ///
  /// In en, this message translates to:
  /// **'Front'**
  String get ankiFrontLabel;

  /// No description provided for @ankiBackLabel.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get ankiBackLabel;

  /// No description provided for @ankiShowAnswer.
  ///
  /// In en, this message translates to:
  /// **'Show answer'**
  String get ankiShowAnswer;

  /// No description provided for @ankiRatingAgain.
  ///
  /// In en, this message translates to:
  /// **'Again'**
  String get ankiRatingAgain;

  /// No description provided for @ankiRatingHard.
  ///
  /// In en, this message translates to:
  /// **'Hard'**
  String get ankiRatingHard;

  /// No description provided for @ankiRatingGood.
  ///
  /// In en, this message translates to:
  /// **'Good'**
  String get ankiRatingGood;

  /// No description provided for @ankiRatingEasy.
  ///
  /// In en, this message translates to:
  /// **'Easy'**
  String get ankiRatingEasy;

  /// No description provided for @ankiNoCardsToStudy.
  ///
  /// In en, this message translates to:
  /// **'No cards to study right now'**
  String get ankiNoCardsToStudy;

  /// No description provided for @ankiNoCardsHint.
  ///
  /// In en, this message translates to:
  /// **'Add new cards or come back later'**
  String get ankiNoCardsHint;

  /// No description provided for @ankiBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get ankiBack;

  /// No description provided for @ankiSyncPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Anki sync'**
  String get ankiSyncPageTitle;

  /// No description provided for @ankiSyncChooseMode.
  ///
  /// In en, this message translates to:
  /// **'Choose a sync mode'**
  String get ankiSyncChooseMode;

  /// No description provided for @ankiSyncModeHelp.
  ///
  /// In en, this message translates to:
  /// **'Login status is stored separately for each service. Switching modes does not merge or overwrite data.'**
  String get ankiSyncModeHelp;

  /// No description provided for @ankiSyncSelfHostedMode.
  ///
  /// In en, this message translates to:
  /// **'Self-hosted server'**
  String get ankiSyncSelfHostedMode;

  /// No description provided for @ankiSyncServerAddress.
  ///
  /// In en, this message translates to:
  /// **'Server address'**
  String get ankiSyncServerAddress;

  /// No description provided for @ankiSyncServerHelp.
  ///
  /// In en, this message translates to:
  /// **'Remote self-hosted servers must use HTTPS; HTTP is allowed for local addresses. The server must support Anki sync v10, and certificate verification is enabled by default.'**
  String get ankiSyncServerHelp;

  /// No description provided for @ankiSyncCustomCaTitle.
  ///
  /// In en, this message translates to:
  /// **'Custom CA certificate (optional)'**
  String get ankiSyncCustomCaTitle;

  /// No description provided for @ankiSyncCustomCaHelp.
  ///
  /// In en, this message translates to:
  /// **'Only enter this when the server uses a self-signed certificate'**
  String get ankiSyncCustomCaHelp;

  /// No description provided for @ankiSyncOfficialHelp.
  ///
  /// In en, this message translates to:
  /// **'Use the official AnkiWeb sync service. Your password is sent only when logging in and is not stored in Stroom.'**
  String get ankiSyncOfficialHelp;

  /// No description provided for @ankiSyncConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected to {service}'**
  String ankiSyncConnected(String service);

  /// No description provided for @ankiSyncNotConnected.
  ///
  /// In en, this message translates to:
  /// **'Not connected to {service}'**
  String ankiSyncNotConnected(String service);

  /// No description provided for @ankiSyncLoginForService.
  ///
  /// In en, this message translates to:
  /// **'Log in to {service}'**
  String ankiSyncLoginForService(String service);

  /// No description provided for @ankiSyncCheckServerStatus.
  ///
  /// In en, this message translates to:
  /// **'Check server status'**
  String get ankiSyncCheckServerStatus;

  /// No description provided for @ankiSyncLogout.
  ///
  /// In en, this message translates to:
  /// **'Log out'**
  String get ankiSyncLogout;

  /// No description provided for @ankiSyncBothWays.
  ///
  /// In en, this message translates to:
  /// **'Two-way sync'**
  String get ankiSyncBothWays;

  /// No description provided for @ankiSyncOverwriteServer.
  ///
  /// In en, this message translates to:
  /// **'Replace server data with local data'**
  String get ankiSyncOverwriteServer;

  /// No description provided for @ankiSyncReplaceLocal.
  ///
  /// In en, this message translates to:
  /// **'Replace local data with server data'**
  String get ankiSyncReplaceLocal;

  /// No description provided for @ankiSyncHelp.
  ///
  /// In en, this message translates to:
  /// **'Two-way sync merges incremental collection changes and transfers media files. If the schema version differs, choose a full upload or download. A failed full download will try to restore the original collection and media directory.'**
  String get ankiSyncHelp;

  /// No description provided for @ankiSyncStatusRestored.
  ///
  /// In en, this message translates to:
  /// **'Restored the securely saved login session'**
  String get ankiSyncStatusRestored;

  /// No description provided for @ankiSyncStatusReadSavedSessionFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read the saved login session. Please log in again.'**
  String get ankiSyncStatusReadSavedSessionFailed;

  /// No description provided for @ankiSyncInvalidServerUrl.
  ///
  /// In en, this message translates to:
  /// **'Server address must be an HTTPS URL. HTTP is allowed only for a local loopback address. User information and query parameters are not allowed.'**
  String get ankiSyncInvalidServerUrl;

  /// No description provided for @ankiSyncStatusSettingsNotSaved.
  ///
  /// In en, this message translates to:
  /// **'Settings not saved: {error}'**
  String ankiSyncStatusSettingsNotSaved(String error);

  /// No description provided for @ankiSyncStatusServerAddressChanged.
  ///
  /// In en, this message translates to:
  /// **'Server address changed. Please log in again to continue.'**
  String get ankiSyncStatusServerAddressChanged;

  /// No description provided for @ankiSyncStatusVerifyingLogin.
  ///
  /// In en, this message translates to:
  /// **'Verifying login…'**
  String get ankiSyncStatusVerifyingLogin;

  /// No description provided for @ankiSyncStatusLoginSuccess.
  ///
  /// In en, this message translates to:
  /// **'Login successful. Your password was not saved; the sync key was encrypted and saved.'**
  String get ankiSyncStatusLoginSuccess;

  /// No description provided for @ankiSyncLoginSuccessPromptTitle.
  ///
  /// In en, this message translates to:
  /// **'Login successful'**
  String get ankiSyncLoginSuccessPromptTitle;

  /// No description provided for @ankiSyncLoginSuccessPromptMessage.
  ///
  /// In en, this message translates to:
  /// **'Would you like to sync your collection now?'**
  String get ankiSyncLoginSuccessPromptMessage;

  /// No description provided for @ankiSyncLoginSuccessPromptSync.
  ///
  /// In en, this message translates to:
  /// **'Sync now'**
  String get ankiSyncLoginSuccessPromptSync;

  /// No description provided for @ankiSyncLoginSuccessPromptLater.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get ankiSyncLoginSuccessPromptLater;

  /// No description provided for @ankiSyncStatusLoginSuccessNoSave.
  ///
  /// In en, this message translates to:
  /// **'Login successful, but the sync key could not be stored securely. You will need to log in again after closing this page.'**
  String get ankiSyncStatusLoginSuccessNoSave;

  /// No description provided for @ankiSyncStatusLoginFailed.
  ///
  /// In en, this message translates to:
  /// **'Login failed: {error}'**
  String ankiSyncStatusLoginFailed(String error);

  /// No description provided for @ankiSyncLoginAnkiWeb.
  ///
  /// In en, this message translates to:
  /// **'Log in to AnkiWeb'**
  String get ankiSyncLoginAnkiWeb;

  /// No description provided for @ankiSyncLoginSelfHosted.
  ///
  /// In en, this message translates to:
  /// **'Log in to self-hosted server'**
  String get ankiSyncLoginSelfHosted;

  /// No description provided for @ankiSyncEmailOrUsername.
  ///
  /// In en, this message translates to:
  /// **'Email / username'**
  String get ankiSyncEmailOrUsername;

  /// No description provided for @ankiSyncEmailOrUsernameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter an email or username'**
  String get ankiSyncEmailOrUsernameRequired;

  /// No description provided for @ankiSyncPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get ankiSyncPassword;

  /// No description provided for @ankiSyncPasswordRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a password'**
  String get ankiSyncPasswordRequired;

  /// No description provided for @ankiSyncLogin.
  ///
  /// In en, this message translates to:
  /// **'Log in'**
  String get ankiSyncLogin;

  /// No description provided for @ankiSyncStatusPreparingServerSettings.
  ///
  /// In en, this message translates to:
  /// **'Preparing server settings…'**
  String get ankiSyncStatusPreparingServerSettings;

  /// No description provided for @ankiSyncStatusReadingCollection.
  ///
  /// In en, this message translates to:
  /// **'Reading server collection status…'**
  String get ankiSyncStatusReadingCollection;

  /// No description provided for @ankiSyncStatusConnectedCollectionEmpty.
  ///
  /// In en, this message translates to:
  /// **'Connected. The server collection is empty.'**
  String get ankiSyncStatusConnectedCollectionEmpty;

  /// No description provided for @ankiSyncStatusConnectedStatusRead.
  ///
  /// In en, this message translates to:
  /// **'Connected. Server status was read.'**
  String get ankiSyncStatusConnectedStatusRead;

  /// No description provided for @ankiSyncStatusUpgradeClient.
  ///
  /// In en, this message translates to:
  /// **'This server requires a newer sync client.'**
  String get ankiSyncStatusUpgradeClient;

  /// No description provided for @ankiSyncStatusCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Status check failed: {error}'**
  String ankiSyncStatusCheckFailed(String error);

  /// No description provided for @ankiSyncStatusPreparingUpload.
  ///
  /// In en, this message translates to:
  /// **'Preparing upload settings…'**
  String get ankiSyncStatusPreparingUpload;

  /// No description provided for @ankiSyncOverwriteServerConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Replace the server collection with the local one?'**
  String get ankiSyncOverwriteServerConfirmTitle;

  /// No description provided for @ankiSyncOverwriteServerConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'The server collection will be fully replaced with local data. Stroom will first keep a backup of the local database.\n\nMedia files will still be synchronized in both directions according to the server media list.'**
  String get ankiSyncOverwriteServerConfirmMessage;

  /// No description provided for @ankiSyncOverwriteServerAction.
  ///
  /// In en, this message translates to:
  /// **'Replace server collection'**
  String get ankiSyncOverwriteServerAction;

  /// No description provided for @ankiSyncStatusBackingUpUploading.
  ///
  /// In en, this message translates to:
  /// **'Backing up and uploading collection…'**
  String get ankiSyncStatusBackingUpUploading;

  /// No description provided for @ankiSyncStatusUploadComplete.
  ///
  /// In en, this message translates to:
  /// **'The server accepted the local collection. Media sync completed: uploaded {uploaded} files, downloaded {downloaded}, deleted {deleted}.{backup} Please check server status again.'**
  String ankiSyncStatusUploadComplete(
    int uploaded,
    int downloaded,
    int deleted,
    String backup,
  );

  /// No description provided for @ankiSyncStatusBackupPath.
  ///
  /// In en, this message translates to:
  /// **'\nLocal backup: {path}'**
  String ankiSyncStatusBackupPath(String path);

  /// No description provided for @ankiSyncStatusMediaSyncIncomplete.
  ///
  /// In en, this message translates to:
  /// **'The server collection was replaced, but media sync did not finish: '**
  String get ankiSyncStatusMediaSyncIncomplete;

  /// No description provided for @ankiSyncStatusUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Upload failed: '**
  String get ankiSyncStatusUploadFailed;

  /// No description provided for @ankiSyncStatusPreparingDownload.
  ///
  /// In en, this message translates to:
  /// **'Preparing download settings…'**
  String get ankiSyncStatusPreparingDownload;

  /// No description provided for @ankiSyncReplaceLocalConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Replace the local collection with the server one?'**
  String get ankiSyncReplaceLocalConfirmTitle;

  /// No description provided for @ankiSyncReplaceLocalConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'The local collection will be replaced with server data. Stroom will first keep a backup of the local database.\n\nServer media will replace local media and missing files will be downloaded. If any step fails or the app exits in the middle, Stroom will restore the local collection and media before opening the decks next time.'**
  String get ankiSyncReplaceLocalConfirmMessage;

  /// No description provided for @ankiSyncReplaceLocalAction.
  ///
  /// In en, this message translates to:
  /// **'Replace local data'**
  String get ankiSyncReplaceLocalAction;

  /// No description provided for @ankiSyncStatusDownloadingValidating.
  ///
  /// In en, this message translates to:
  /// **'Downloading and validating collection…'**
  String get ankiSyncStatusDownloadingValidating;

  /// No description provided for @ankiSyncStatusDownloadComplete.
  ///
  /// In en, this message translates to:
  /// **'The local collection was replaced and passed the SQLite check. Media sync completed: downloaded {downloaded} files, uploaded {uploaded}, deleted {deleted}.{backup} Please check server status again.'**
  String ankiSyncStatusDownloadComplete(
    int downloaded,
    int uploaded,
    int deleted,
    String backup,
  );

  /// No description provided for @ankiSyncStatusDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Download failed: {error}'**
  String ankiSyncStatusDownloadFailed(String error);

  /// No description provided for @ankiSyncStatusPreparingSync.
  ///
  /// In en, this message translates to:
  /// **'Preparing sync…'**
  String get ankiSyncStatusPreparingSync;

  /// No description provided for @ankiSyncStatusMergingChanges.
  ///
  /// In en, this message translates to:
  /// **'Merging collection changes…'**
  String get ankiSyncStatusMergingChanges;

  /// No description provided for @ankiSyncStatusMergeCompleteSyncMedia.
  ///
  /// In en, this message translates to:
  /// **'Collection changes merged. Syncing media files…'**
  String get ankiSyncStatusMergeCompleteSyncMedia;

  /// No description provided for @ankiSyncStatusChangedNotes.
  ///
  /// In en, this message translates to:
  /// **'{notes} notes, {cards} cards, and {reviews} review records added or updated'**
  String ankiSyncStatusChangedNotes(int notes, int cards, int reviews);

  /// No description provided for @ankiSyncStatusNoCollectionChanges.
  ///
  /// In en, this message translates to:
  /// **'No collection changes to merge'**
  String get ankiSyncStatusNoCollectionChanges;

  /// No description provided for @ankiSyncStatusTwoWayComplete.
  ///
  /// In en, this message translates to:
  /// **'Two-way sync complete: {collection}; media uploaded {uploaded}, downloaded {downloaded}, deleted {deleted}.'**
  String ankiSyncStatusTwoWayComplete(
    String collection,
    int uploaded,
    int downloaded,
    int deleted,
  );

  /// No description provided for @ankiSyncStatusCollectionMergedMediaIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Collection changes were merged, but media sync did not finish: '**
  String get ankiSyncStatusCollectionMergedMediaIncomplete;

  /// No description provided for @ankiSyncStatusSyncIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Sync did not finish: '**
  String get ankiSyncStatusSyncIncomplete;

  /// No description provided for @ankiSyncStatusClearingLogin.
  ///
  /// In en, this message translates to:
  /// **'Clearing login session…'**
  String get ankiSyncStatusClearingLogin;

  /// No description provided for @ankiSyncStatusLoggedOut.
  ///
  /// In en, this message translates to:
  /// **'Logged out. The sync key was deleted from secure storage.'**
  String get ankiSyncStatusLoggedOut;

  /// No description provided for @ankiSyncStatusClearLoginFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not clear the saved login session'**
  String get ankiSyncStatusClearLoginFailed;

  /// No description provided for @ankiSyncStatusOperationIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Operation did not finish. Check secure storage, network, and server address.'**
  String get ankiSyncStatusOperationIncomplete;

  /// No description provided for @ankiSyncUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get ankiSyncUnknown;

  /// No description provided for @ankiSyncServerCollectionEmpty.
  ///
  /// In en, this message translates to:
  /// **'Server collection is empty'**
  String get ankiSyncServerCollectionEmpty;

  /// No description provided for @ankiSyncServerCollectionAvailable.
  ///
  /// In en, this message translates to:
  /// **'Server collection is available'**
  String get ankiSyncServerCollectionAvailable;

  /// No description provided for @ankiSyncSchemaStatus.
  ///
  /// In en, this message translates to:
  /// **'Schema version {schema} · USN {usn} · Modified {modified}'**
  String ankiSyncSchemaStatus(int schema, int usn, String modified);

  /// No description provided for @asrSettingsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get asrSettingsTooltip;

  /// No description provided for @asrClearTooltip.
  ///
  /// In en, this message translates to:
  /// **'Clear selected audio'**
  String get asrClearTooltip;

  /// No description provided for @asrClearTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear selected audio?'**
  String get asrClearTitle;

  /// No description provided for @asrClearDescription.
  ///
  /// In en, this message translates to:
  /// **'This removes the selected audio from this task. Original files are kept.'**
  String get asrClearDescription;

  /// No description provided for @asrLongPressToReorder.
  ///
  /// In en, this message translates to:
  /// **'Long press to reorder'**
  String get asrLongPressToReorder;

  /// No description provided for @asrCompressionFollowProvider.
  ///
  /// In en, this message translates to:
  /// **'Follow provider'**
  String get asrCompressionFollowProvider;

  /// No description provided for @asrCompressionTooltip.
  ///
  /// In en, this message translates to:
  /// **'Compression for this task'**
  String get asrCompressionTooltip;

  /// No description provided for @asrPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Audio Transcription'**
  String get asrPageTitle;

  /// No description provided for @clear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clear;

  /// No description provided for @configure.
  ///
  /// In en, this message translates to:
  /// **'Configure'**
  String get configure;

  /// No description provided for @asrModel.
  ///
  /// In en, this message translates to:
  /// **'Recognition model'**
  String get asrModel;

  /// No description provided for @reselectModel.
  ///
  /// In en, this message translates to:
  /// **'Please select a model again'**
  String get reselectModel;

  /// No description provided for @selectAsrModel.
  ///
  /// In en, this message translates to:
  /// **'Select a recognition model'**
  String get selectAsrModel;

  /// No description provided for @enterPublicAudioUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter a public audio URL'**
  String get enterPublicAudioUrl;

  /// No description provided for @recordingSelection.
  ///
  /// In en, this message translates to:
  /// **'Recordings'**
  String get recordingSelection;

  /// No description provided for @audioFiles.
  ///
  /// In en, this message translates to:
  /// **'Audio files'**
  String get audioFiles;

  /// No description provided for @noAudioSelected.
  ///
  /// In en, this message translates to:
  /// **'No audio files selected'**
  String get noAudioSelected;

  /// No description provided for @supportedAudioFormats.
  ///
  /// In en, this message translates to:
  /// **'Supports common audio formats such as WAV, MP3, M4A, and OGG'**
  String get supportedAudioFormats;

  /// No description provided for @asrSelectedAudioCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No audio files selected} one{{count} audio file selected} other{{count} audio files selected}}'**
  String asrSelectedAudioCount(int count);

  /// No description provided for @asrSelectedAudioCountShort.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} audio file selected} other{{count} audio files selected}}'**
  String asrSelectedAudioCountShort(int count);

  /// No description provided for @asrReselect.
  ///
  /// In en, this message translates to:
  /// **'Select again'**
  String get asrReselect;

  /// No description provided for @asrUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'URL | Public link'**
  String get asrUrlLabel;

  /// No description provided for @asrErrorDetails.
  ///
  /// In en, this message translates to:
  /// **'View error details'**
  String get asrErrorDetails;

  /// No description provided for @asrResultSaved.
  ///
  /// In en, this message translates to:
  /// **'Transcription result saved'**
  String get asrResultSaved;

  /// No description provided for @asrWorking.
  ///
  /// In en, this message translates to:
  /// **'Transcribing…'**
  String get asrWorking;

  /// No description provided for @asrStart.
  ///
  /// In en, this message translates to:
  /// **'Start transcription'**
  String get asrStart;

  /// No description provided for @saveTo.
  ///
  /// In en, this message translates to:
  /// **'Save to'**
  String get saveTo;

  /// No description provided for @rootFolder.
  ///
  /// In en, this message translates to:
  /// **'Root folder'**
  String get rootFolder;

  /// No description provided for @chooseSaveFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose a folder'**
  String get chooseSaveFolder;

  /// No description provided for @linkAlreadyAdded.
  ///
  /// In en, this message translates to:
  /// **'This link is already in the list'**
  String get linkAlreadyAdded;

  /// No description provided for @chooseAudioSource.
  ///
  /// In en, this message translates to:
  /// **'Choose an audio source'**
  String get chooseAudioSource;

  /// No description provided for @inAppRecordings.
  ///
  /// In en, this message translates to:
  /// **'In-app recordings'**
  String get inAppRecordings;

  /// No description provided for @chooseGeneratedRecordings.
  ///
  /// In en, this message translates to:
  /// **'Choose from generated recordings'**
  String get chooseGeneratedRecordings;

  /// No description provided for @systemAudioFiles.
  ///
  /// In en, this message translates to:
  /// **'System audio files'**
  String get systemAudioFiles;

  /// No description provided for @chooseDeviceAudioFiles.
  ///
  /// In en, this message translates to:
  /// **'Choose files from your device'**
  String get chooseDeviceAudioFiles;

  /// No description provided for @cannotReadAudioFile.
  ///
  /// In en, this message translates to:
  /// **'Could not read the audio file'**
  String get cannotReadAudioFile;

  /// No description provided for @chooseAudioFileFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not select audio file: {details}'**
  String chooseAudioFileFailed(String details);

  /// No description provided for @chooseInAppRecording.
  ///
  /// In en, this message translates to:
  /// **'Choose in-app recordings'**
  String get chooseInAppRecording;

  /// No description provided for @noRecordings.
  ///
  /// In en, this message translates to:
  /// **'No recordings'**
  String get noRecordings;

  /// No description provided for @durationSeconds.
  ///
  /// In en, this message translates to:
  /// **'{seconds, plural, one{{seconds} sec} other{{seconds} secs}}'**
  String durationSeconds(int seconds);

  /// No description provided for @asrNeedsProvider.
  ///
  /// In en, this message translates to:
  /// **'Configure an audio transcription provider and model in Settings first'**
  String get asrNeedsProvider;

  /// No description provided for @asrModelUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The original recognition model is unavailable or cannot be verified. Please select a model again.'**
  String get asrModelUnavailable;

  /// No description provided for @asrUrlProviderRemoveFiles.
  ///
  /// In en, this message translates to:
  /// **'This provider uploads audio by URL. Remove local audio files and try again.'**
  String get asrUrlProviderRemoveFiles;

  /// No description provided for @asrFileProviderRemoveUrls.
  ///
  /// In en, this message translates to:
  /// **'This provider uploads audio files and does not support transcription by link. Remove links and try again.'**
  String get asrFileProviderRemoveUrls;

  /// No description provided for @asrTaskStartFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not start the task: {details}'**
  String asrTaskStartFailed(String details);

  /// No description provided for @asrInvalidUrl.
  ///
  /// In en, this message translates to:
  /// **'Invalid URL. It must start with http:// or https://'**
  String get asrInvalidUrl;

  /// No description provided for @asrEnterAudioUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter an audio URL'**
  String get asrEnterAudioUrl;

  /// No description provided for @asrUrlProviderHelp.
  ///
  /// In en, this message translates to:
  /// **'This provider uploads audio by URL. Enter a public audio URL (http/https).'**
  String get asrUrlProviderHelp;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @add.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get add;

  /// No description provided for @ttsPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get ttsPageTitle;

  /// No description provided for @ttsAudioImportedCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} audio file imported} other{{count} audio files imported}}'**
  String ttsAudioImportedCount(int count);

  /// No description provided for @ttsImportFailed.
  ///
  /// In en, this message translates to:
  /// **'Import failed: {details}'**
  String ttsImportFailed(String details);

  /// No description provided for @ttsFileReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read file data'**
  String get ttsFileReadFailed;

  /// No description provided for @ttsExportAudioFile.
  ///
  /// In en, this message translates to:
  /// **'Export audio file'**
  String get ttsExportAudioFile;

  /// No description provided for @ttsExportedTo.
  ///
  /// In en, this message translates to:
  /// **'Exported to: {path}'**
  String ttsExportedTo(String path);

  /// No description provided for @ttsExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed: {details}'**
  String ttsExportFailed(String details);

  /// No description provided for @ttsConfirmRegenerate.
  ///
  /// In en, this message translates to:
  /// **'Confirm regeneration'**
  String get ttsConfirmRegenerate;

  /// No description provided for @ttsRegenerateConfirmFile.
  ///
  /// In en, this message translates to:
  /// **'Regenerate audio “{fileName}”?'**
  String ttsRegenerateConfirmFile(String fileName);

  /// No description provided for @ttsRegenerateOverwrite.
  ///
  /// In en, this message translates to:
  /// **'The original audio file will be replaced after regeneration.'**
  String get ttsRegenerateOverwrite;

  /// No description provided for @ttsRegenerate.
  ///
  /// In en, this message translates to:
  /// **'Regenerate audio'**
  String get ttsRegenerate;

  /// No description provided for @ttsCopiedFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not copy: {details}'**
  String ttsCopiedFailed(String details);

  /// No description provided for @ttsChooseExportFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose export folder'**
  String get ttsChooseExportFolder;

  /// No description provided for @ttsExportAudio.
  ///
  /// In en, this message translates to:
  /// **'Export audio'**
  String get ttsExportAudio;

  /// No description provided for @ttsExportedCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} file exported} other{{count} files exported}}'**
  String ttsExportedCount(int count);

  /// No description provided for @ttsFolderExport.
  ///
  /// In en, this message translates to:
  /// **'Export folder'**
  String get ttsFolderExport;

  /// No description provided for @ttsWebFolderExportHelp.
  ///
  /// In en, this message translates to:
  /// **'Your browser cannot choose an export folder. A ZIP file will be downloaded with the folder structure preserved.'**
  String get ttsWebFolderExportHelp;

  /// No description provided for @ttsDownloadZip.
  ///
  /// In en, this message translates to:
  /// **'Download ZIP file'**
  String get ttsDownloadZip;

  /// No description provided for @ttsExportAudioFolder.
  ///
  /// In en, this message translates to:
  /// **'Export audio folder'**
  String get ttsExportAudioFolder;

  /// No description provided for @ttsRecord.
  ///
  /// In en, this message translates to:
  /// **'Record'**
  String get ttsRecord;

  /// No description provided for @ttsImport.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get ttsImport;

  /// No description provided for @ttsPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get ttsPlay;

  /// No description provided for @ttsExportLocal.
  ///
  /// In en, this message translates to:
  /// **'Export to device'**
  String get ttsExportLocal;

  /// No description provided for @ttsRegenerateQuestion.
  ///
  /// In en, this message translates to:
  /// **'Regenerate'**
  String get ttsRegenerateQuestion;

  /// No description provided for @ttsNeedsProvider.
  ///
  /// In en, this message translates to:
  /// **'Configure a speech synthesis provider and model in Settings first'**
  String get ttsNeedsProvider;

  /// No description provided for @ttsAddedToTasks.
  ///
  /// In en, this message translates to:
  /// **'Added to the task list. Generating in the background…'**
  String get ttsAddedToTasks;

  /// No description provided for @ttsCreateTitle.
  ///
  /// In en, this message translates to:
  /// **'Speech Synthesis'**
  String get ttsCreateTitle;

  /// No description provided for @ttsOriginalTitle.
  ///
  /// In en, this message translates to:
  /// **'Recording title'**
  String get ttsOriginalTitle;

  /// No description provided for @ttsUseOriginalTitle.
  ///
  /// In en, this message translates to:
  /// **'Use original title'**
  String get ttsUseOriginalTitle;

  /// No description provided for @ttsAudioFileNameHint.
  ///
  /// In en, this message translates to:
  /// **'Saved audio file name (optional)'**
  String get ttsAudioFileNameHint;

  /// No description provided for @ttsTextToConvert.
  ///
  /// In en, this message translates to:
  /// **'Text to convert'**
  String get ttsTextToConvert;

  /// No description provided for @ttsSpeechContent.
  ///
  /// In en, this message translates to:
  /// **'Speech content'**
  String get ttsSpeechContent;

  /// No description provided for @ttsTextHint.
  ///
  /// In en, this message translates to:
  /// **'Enter text to convert to speech…'**
  String get ttsTextHint;

  /// No description provided for @ttsFullscreenEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit in full screen'**
  String get ttsFullscreenEdit;

  /// No description provided for @ttsTextLimitWarning.
  ///
  /// In en, this message translates to:
  /// **'Text exceeds the limit (maximum {limit} characters)'**
  String ttsTextLimitWarning(int limit);

  /// No description provided for @ttsImportText.
  ///
  /// In en, this message translates to:
  /// **'Import text'**
  String get ttsImportText;

  /// No description provided for @ttsPaste.
  ///
  /// In en, this message translates to:
  /// **'Paste text'**
  String get ttsPaste;

  /// No description provided for @ttsImportTextFiles.
  ///
  /// In en, this message translates to:
  /// **'Import TXT or Markdown files'**
  String get ttsImportTextFiles;

  /// No description provided for @ttsClipboardEmpty.
  ///
  /// In en, this message translates to:
  /// **'The clipboard has no text.'**
  String get ttsClipboardEmpty;

  /// No description provided for @ttsTextImportFailed.
  ///
  /// In en, this message translates to:
  /// **'Text import failed: {details}'**
  String ttsTextImportFailed(String details);

  /// No description provided for @ttsLongPressToSort.
  ///
  /// In en, this message translates to:
  /// **'Long press to drag and reorder'**
  String get ttsLongPressToSort;

  /// No description provided for @ttsReplaceText.
  ///
  /// In en, this message translates to:
  /// **'Replace text'**
  String get ttsReplaceText;

  /// No description provided for @ttsAppendText.
  ///
  /// In en, this message translates to:
  /// **'Append to end'**
  String get ttsAppendText;

  /// No description provided for @ttsReplaceTextConfirm.
  ///
  /// In en, this message translates to:
  /// **'Replace the current conversion text with the imported files?'**
  String get ttsReplaceTextConfirm;

  /// No description provided for @ttsClearDraft.
  ///
  /// In en, this message translates to:
  /// **'Clear draft'**
  String get ttsClearDraft;

  /// No description provided for @ttsClearDraftConfirm.
  ///
  /// In en, this message translates to:
  /// **'This clears the title, conversion text, voice instructions, and custom parameter values. It does not delete saved audio files.'**
  String get ttsClearDraftConfirm;

  /// No description provided for @ttsRemoveImportedFile.
  ///
  /// In en, this message translates to:
  /// **'Remove file'**
  String get ttsRemoveImportedFile;

  /// No description provided for @ttsKeepCurrentText.
  ///
  /// In en, this message translates to:
  /// **'Keep current text'**
  String get ttsKeepCurrentText;

  /// No description provided for @ttsReplaceAfterPicking.
  ///
  /// In en, this message translates to:
  /// **'Confirm replacement after choosing files'**
  String get ttsReplaceAfterPicking;

  /// No description provided for @ttsImportTextDescription.
  ///
  /// In en, this message translates to:
  /// **'Choose one or more text files'**
  String get ttsImportTextDescription;

  /// No description provided for @ttsPasteTextDescription.
  ///
  /// In en, this message translates to:
  /// **'Append clipboard text to the end'**
  String get ttsPasteTextDescription;

  /// No description provided for @ttsTextImportUnsupportedFile.
  ///
  /// In en, this message translates to:
  /// **'Unsupported file type. Choose a TXT or Markdown file.'**
  String get ttsTextImportUnsupportedFile;

  /// No description provided for @ttsTextImportEmpty.
  ///
  /// In en, this message translates to:
  /// **'The text file is empty.'**
  String get ttsTextImportEmpty;

  /// No description provided for @ttsTextImportInvalidEncoding.
  ///
  /// In en, this message translates to:
  /// **'The file is not valid UTF-8.'**
  String get ttsTextImportInvalidEncoding;

  /// No description provided for @ttsTextImportTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The file or selection exceeds the 10 MB limit.'**
  String get ttsTextImportTooLarge;

  /// No description provided for @ttsTextImportReadError.
  ///
  /// In en, this message translates to:
  /// **'Could not read the file. Try choosing it again.'**
  String get ttsTextImportReadError;

  /// No description provided for @ttsSynthesisConfig.
  ///
  /// In en, this message translates to:
  /// **'Synthesis settings'**
  String get ttsSynthesisConfig;

  /// No description provided for @ttsVoiceAndSoundHelp.
  ///
  /// In en, this message translates to:
  /// **'Adjust the voice and sound'**
  String get ttsVoiceAndSoundHelp;

  /// No description provided for @ttsProviderSettingsLead.
  ///
  /// In en, this message translates to:
  /// **'in '**
  String get ttsProviderSettingsLead;

  /// No description provided for @ttsProviderSettings.
  ///
  /// In en, this message translates to:
  /// **'TTS provider settings'**
  String get ttsProviderSettings;

  /// No description provided for @ttsProviderSettingsTail.
  ///
  /// In en, this message translates to:
  /// **' to configure more parameters'**
  String get ttsProviderSettingsTail;

  /// No description provided for @ttsEditText.
  ///
  /// In en, this message translates to:
  /// **'Edit text'**
  String get ttsEditText;

  /// No description provided for @ttsClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get ttsClose;

  /// No description provided for @ttsVoice.
  ///
  /// In en, this message translates to:
  /// **'Voice'**
  String get ttsVoice;

  /// No description provided for @ttsSelectVoice.
  ///
  /// In en, this message translates to:
  /// **'Select a voice'**
  String get ttsSelectVoice;

  /// No description provided for @ttsSpeed.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get ttsSpeed;

  /// No description provided for @ttsNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get ttsNormal;

  /// No description provided for @ttsVolume.
  ///
  /// In en, this message translates to:
  /// **'Volume'**
  String get ttsVolume;

  /// No description provided for @ttsInstruction.
  ///
  /// In en, this message translates to:
  /// **'Speaking style instruction'**
  String get ttsInstruction;

  /// No description provided for @ttsInstructionHint.
  ///
  /// In en, this message translates to:
  /// **'For example: Speak in a cheerful and excited tone'**
  String get ttsInstructionHint;

  /// No description provided for @ttsCustomParams.
  ///
  /// In en, this message translates to:
  /// **'Custom parameters'**
  String get ttsCustomParams;

  /// No description provided for @ttsDefaultValue.
  ///
  /// In en, this message translates to:
  /// **'Default: {value}'**
  String ttsDefaultValue(Object value);

  /// No description provided for @ttsGenerateRecording.
  ///
  /// In en, this message translates to:
  /// **'Generate recording'**
  String get ttsGenerateRecording;

  /// No description provided for @ttsSaveAs.
  ///
  /// In en, this message translates to:
  /// **'Save as: {path}/{name}.{format}'**
  String ttsSaveAs(String path, String name, String format);

  /// No description provided for @ttsChooseSaveFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose a folder'**
  String get ttsChooseSaveFolder;

  /// No description provided for @ttsFillTextError.
  ///
  /// In en, this message translates to:
  /// **'Enter text to convert'**
  String get ttsFillTextError;

  /// No description provided for @voiceBatchTitle.
  ///
  /// In en, this message translates to:
  /// **'Add voices in bulk'**
  String get voiceBatchTitle;

  /// No description provided for @voiceBatchConfirm.
  ///
  /// In en, this message translates to:
  /// **'Add selected voices'**
  String get voiceBatchConfirm;

  /// No description provided for @voiceBatchSeparator.
  ///
  /// In en, this message translates to:
  /// **'Separator:'**
  String get voiceBatchSeparator;

  /// No description provided for @voiceBatchCustomSeparatorHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a custom separator'**
  String get voiceBatchCustomSeparatorHint;

  /// No description provided for @voiceBatchFieldOrder.
  ///
  /// In en, this message translates to:
  /// **'Field order:'**
  String get voiceBatchFieldOrder;

  /// No description provided for @voiceBatchNameThenId.
  ///
  /// In en, this message translates to:
  /// **'1st = name, 2nd = ID'**
  String get voiceBatchNameThenId;

  /// No description provided for @voiceBatchIdThenName.
  ///
  /// In en, this message translates to:
  /// **'1st = ID, 2nd = name'**
  String get voiceBatchIdThenName;

  /// No description provided for @voiceBatchColumnChoice.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Detected {count} column. Choose the starting column for the name/ID:} other{Detected {count} columns. Choose the starting column for the name/ID:}}'**
  String voiceBatchColumnChoice(int count);

  /// No description provided for @voiceBatchColumn.
  ///
  /// In en, this message translates to:
  /// **'Column {index}: {sample}'**
  String voiceBatchColumn(int index, String sample);

  /// No description provided for @voiceBatchSingleColumn.
  ///
  /// In en, this message translates to:
  /// **'One column detected. All values will be used as IDs (name = ID).'**
  String get voiceBatchSingleColumn;

  /// No description provided for @voiceBatchInputHint.
  ///
  /// In en, this message translates to:
  /// **'Separate name and ID with Tab, commas, semicolons, or vertical bars (one pair per line)'**
  String get voiceBatchInputHint;

  /// No description provided for @voiceBatchNoPreview.
  ///
  /// In en, this message translates to:
  /// **'Nothing to preview'**
  String get voiceBatchNoPreview;

  /// No description provided for @voiceName.
  ///
  /// In en, this message translates to:
  /// **'Voice name'**
  String get voiceName;

  /// No description provided for @voiceId.
  ///
  /// In en, this message translates to:
  /// **'Voice ID'**
  String get voiceId;

  /// No description provided for @status.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get status;

  /// No description provided for @voiceNew.
  ///
  /// In en, this message translates to:
  /// **'✅ New'**
  String get voiceNew;

  /// No description provided for @voiceIdExists.
  ///
  /// In en, this message translates to:
  /// **'⚠️ ID already exists'**
  String get voiceIdExists;

  /// No description provided for @voiceFormatError.
  ///
  /// In en, this message translates to:
  /// **'❌ Format error{details}'**
  String voiceFormatError(String details);

  /// No description provided for @voiceDuplicateIds.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} duplicate ID found: {ids}} other{{count} duplicate IDs found: {ids}}}'**
  String voiceDuplicateIds(int count, String ids);

  /// No description provided for @voiceInsufficientColumnData.
  ///
  /// In en, this message translates to:
  /// **'Not enough data in the selected columns'**
  String get voiceInsufficientColumnData;

  /// No description provided for @voiceCustomSeparator.
  ///
  /// In en, this message translates to:
  /// **'Custom…'**
  String get voiceCustomSeparator;

  /// No description provided for @voiceCommaSeparator.
  ///
  /// In en, this message translates to:
  /// **'Comma (,)'**
  String get voiceCommaSeparator;

  /// No description provided for @voiceSemicolonSeparator.
  ///
  /// In en, this message translates to:
  /// **'Semicolon (;)'**
  String get voiceSemicolonSeparator;

  /// No description provided for @voicePipeSeparator.
  ///
  /// In en, this message translates to:
  /// **'Vertical bar (|)'**
  String get voicePipeSeparator;

  /// No description provided for @voiceTabSeparator.
  ///
  /// In en, this message translates to:
  /// **'Tab'**
  String get voiceTabSeparator;

  /// No description provided for @voiceEditorTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit voices'**
  String get voiceEditorTitle;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @voiceAddRow.
  ///
  /// In en, this message translates to:
  /// **'Add row'**
  String get voiceAddRow;

  /// No description provided for @voiceBatchAdd.
  ///
  /// In en, this message translates to:
  /// **'Add in bulk'**
  String get voiceBatchAdd;

  /// No description provided for @voiceNoneAdd.
  ///
  /// In en, this message translates to:
  /// **'No voices yet. Add one to get started.'**
  String get voiceNoneAdd;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @voiceDuplicateResolution.
  ///
  /// In en, this message translates to:
  /// **'The following voice IDs are duplicated. Choose how to handle each one:'**
  String get voiceDuplicateResolution;

  /// No description provided for @update.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get update;

  /// No description provided for @skip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get skip;

  /// No description provided for @voiceDuplicatesRemaining.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} duplicate remains} other{{count} duplicates remain}}'**
  String voiceDuplicatesRemaining(int count);

  /// No description provided for @continueEditing.
  ///
  /// In en, this message translates to:
  /// **'Continue editing'**
  String get continueEditing;

  /// No description provided for @asrRetryIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Retry audio is incomplete. Clear the list and select all audio again.'**
  String get asrRetryIncomplete;

  /// No description provided for @asrRetryAudioUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Retry audio data could not be read. Select the audio again: {details}'**
  String asrRetryAudioUnreadable(String details);

  /// No description provided for @asrLegacyRetryUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Legacy retry audio is unavailable. Select the audio again.'**
  String get asrLegacyRetryUnavailable;

  /// No description provided for @asrRetryDataUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Retry data could not be read. Select the audio again.'**
  String get asrRetryDataUnreadable;

  /// No description provided for @ttsSynthesisModel.
  ///
  /// In en, this message translates to:
  /// **'Synthesis model'**
  String get ttsSynthesisModel;

  /// No description provided for @asrRetryUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Retry audio is unavailable. Select the audio again.'**
  String get asrRetryUnavailable;

  /// No description provided for @chatRequest.
  ///
  /// In en, this message translates to:
  /// **'Request'**
  String get chatRequest;

  /// No description provided for @chatResponse.
  ///
  /// In en, this message translates to:
  /// **'Response'**
  String get chatResponse;

  /// No description provided for @chatNoErrorDetails.
  ///
  /// In en, this message translates to:
  /// **'No details available'**
  String get chatNoErrorDetails;

  /// No description provided for @ttsInstructionDescription.
  ///
  /// In en, this message translates to:
  /// **'Describe tone, emotion, speed, accent, and other qualities in natural language. The model adjusts the synthesized voice accordingly.'**
  String get ttsInstructionDescription;

  /// No description provided for @audioPlayerSourceTextSource.
  ///
  /// In en, this message translates to:
  /// **'Choose source text'**
  String get audioPlayerSourceTextSource;

  /// No description provided for @audioPlayerChooseInAppText.
  ///
  /// In en, this message translates to:
  /// **'Choose in app text'**
  String get audioPlayerChooseInAppText;

  /// No description provided for @audioPlayerChooseSavedTextSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a saved text file from the app'**
  String get audioPlayerChooseSavedTextSubtitle;

  /// No description provided for @audioPlayerChooseSystemText.
  ///
  /// In en, this message translates to:
  /// **'Choose system text file'**
  String get audioPlayerChooseSystemText;

  /// No description provided for @audioPlayerChooseDeviceTextSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a text file from device storage'**
  String get audioPlayerChooseDeviceTextSubtitle;

  /// No description provided for @audioPlayerSelectInAppText.
  ///
  /// In en, this message translates to:
  /// **'Choose in app text'**
  String get audioPlayerSelectInAppText;

  /// No description provided for @audioPlayerNoTextFiles.
  ///
  /// In en, this message translates to:
  /// **'No text files yet'**
  String get audioPlayerNoTextFiles;

  /// No description provided for @audioPlayerCharacterCount.
  ///
  /// In en, this message translates to:
  /// **'{count} characters'**
  String audioPlayerCharacterCount(int count);

  /// No description provided for @audioPlayerSelectTextFailure.
  ///
  /// In en, this message translates to:
  /// **'Failed to select text: {error}'**
  String audioPlayerSelectTextFailure(String error);

  /// No description provided for @audioPlayerCannotReadTextFile.
  ///
  /// In en, this message translates to:
  /// **'Unable to read text file'**
  String get audioPlayerCannotReadTextFile;

  /// No description provided for @audioPlayerUploadTextFailure.
  ///
  /// In en, this message translates to:
  /// **'Failed to upload source text: {error}'**
  String audioPlayerUploadTextFailure(String error);

  /// No description provided for @audioPlayerTextContentEmpty.
  ///
  /// In en, this message translates to:
  /// **'Text is empty'**
  String get audioPlayerTextContentEmpty;

  /// No description provided for @audioPlayerSaveTextFailure.
  ///
  /// In en, this message translates to:
  /// **'Failed to save source text: {error}'**
  String audioPlayerSaveTextFailure(String error);

  /// No description provided for @audioPlayerSourceTextUploaded.
  ///
  /// In en, this message translates to:
  /// **'Source text uploaded'**
  String get audioPlayerSourceTextUploaded;

  /// No description provided for @audioPlayerSourceTextUpdated.
  ///
  /// In en, this message translates to:
  /// **'Source text updated'**
  String get audioPlayerSourceTextUpdated;

  /// No description provided for @audioPlayerConfigureTtsProvider.
  ///
  /// In en, this message translates to:
  /// **'Configure a TTS provider first'**
  String get audioPlayerConfigureTtsProvider;

  /// No description provided for @audioPlayerNoStreamingModels.
  ///
  /// In en, this message translates to:
  /// **'No model supports streaming playback'**
  String get audioPlayerNoStreamingModels;

  /// No description provided for @audioPlayerSelectStreamingModel.
  ///
  /// In en, this message translates to:
  /// **'Select a streaming playback model'**
  String get audioPlayerSelectStreamingModel;

  /// No description provided for @audioPlayerProviderFallback.
  ///
  /// In en, this message translates to:
  /// **'Provider'**
  String get audioPlayerProviderFallback;

  /// No description provided for @audioPlayerStartStreaming.
  ///
  /// In en, this message translates to:
  /// **'Starting streaming playback: {model}'**
  String audioPlayerStartStreaming(String model);

  /// No description provided for @audioPlayerFileNotFound.
  ///
  /// In en, this message translates to:
  /// **'Audio file not found: {path}'**
  String audioPlayerFileNotFound(String path);

  /// No description provided for @audioPlayerUnableToLoadAudio.
  ///
  /// In en, this message translates to:
  /// **'Unable to load audio data'**
  String get audioPlayerUnableToLoadAudio;

  /// No description provided for @audioPlayerSourceText.
  ///
  /// In en, this message translates to:
  /// **'Source text'**
  String get audioPlayerSourceText;

  /// No description provided for @audioPlayerNoSourceText.
  ///
  /// In en, this message translates to:
  /// **'(No source text)'**
  String get audioPlayerNoSourceText;

  /// No description provided for @audioPlayerUploadSourceText.
  ///
  /// In en, this message translates to:
  /// **'Upload source text'**
  String get audioPlayerUploadSourceText;

  /// No description provided for @audioPlayerEditSourceText.
  ///
  /// In en, this message translates to:
  /// **'Edit source text'**
  String get audioPlayerEditSourceText;

  /// No description provided for @audioPlayerCompanionTextMissing.
  ///
  /// In en, this message translates to:
  /// **'No companion text file found'**
  String get audioPlayerCompanionTextMissing;

  /// No description provided for @audioPlayerPlaySelection.
  ///
  /// In en, this message translates to:
  /// **'Play selection'**
  String get audioPlayerPlaySelection;

  /// No description provided for @audioPlayerGenerateSelection.
  ///
  /// In en, this message translates to:
  /// **'Generate selection'**
  String get audioPlayerGenerateSelection;

  /// No description provided for @audioPlayerPlaying.
  ///
  /// In en, this message translates to:
  /// **'Playing...'**
  String get audioPlayerPlaying;

  /// No description provided for @audioPlayerPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get audioPlayerPaused;

  /// No description provided for @audioPlayerPlaybackSpeed.
  ///
  /// In en, this message translates to:
  /// **'Playback speed'**
  String get audioPlayerPlaybackSpeed;

  /// No description provided for @audioPlayerFailed.
  ///
  /// In en, this message translates to:
  /// **'Playback failed'**
  String get audioPlayerFailed;

  /// No description provided for @audioPlayerRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get audioPlayerRetry;

  /// No description provided for @audioPlayerLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading audio...'**
  String get audioPlayerLoading;

  /// No description provided for @audioPlayerClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get audioPlayerClose;

  /// No description provided for @audioRecordingBrowserUnsupportedShort.
  ///
  /// In en, this message translates to:
  /// **'Recording is not supported in the browser. Use the app version.'**
  String get audioRecordingBrowserUnsupportedShort;

  /// No description provided for @audioRecordingMicrophonePermissionRequired.
  ///
  /// In en, this message translates to:
  /// **'Microphone permission is required to record'**
  String get audioRecordingMicrophonePermissionRequired;

  /// No description provided for @audioRecordingStartFailure.
  ///
  /// In en, this message translates to:
  /// **'Failed to start recording: {error}'**
  String audioRecordingStartFailure(String error);

  /// No description provided for @audioRecordingPauseFailure.
  ///
  /// In en, this message translates to:
  /// **'Failed to pause recording: {error}'**
  String audioRecordingPauseFailure(String error);

  /// No description provided for @audioRecordingResumeFailure.
  ///
  /// In en, this message translates to:
  /// **'Failed to resume recording: {error}'**
  String audioRecordingResumeFailure(String error);

  /// No description provided for @audioRecordingInvalidFile.
  ///
  /// In en, this message translates to:
  /// **'Recording file is invalid. Record again.'**
  String get audioRecordingInvalidFile;

  /// No description provided for @audioRecordingStopFailure.
  ///
  /// In en, this message translates to:
  /// **'Failed to stop recording: {error}'**
  String audioRecordingStopFailure(String error);

  /// No description provided for @audioRecordingFileNotFound.
  ///
  /// In en, this message translates to:
  /// **'Recording file not found'**
  String get audioRecordingFileNotFound;

  /// No description provided for @audioRecordingFileEmpty.
  ///
  /// In en, this message translates to:
  /// **'Recording file is empty'**
  String get audioRecordingFileEmpty;

  /// No description provided for @audioRecordingSaved.
  ///
  /// In en, this message translates to:
  /// **'Recording saved: {name}'**
  String audioRecordingSaved(String name);

  /// No description provided for @audioRecordingSaveFailure.
  ///
  /// In en, this message translates to:
  /// **'Failed to save recording: {error}'**
  String audioRecordingSaveFailure(String error);

  /// No description provided for @audioRecordingTitle.
  ///
  /// In en, this message translates to:
  /// **'Recording'**
  String get audioRecordingTitle;

  /// No description provided for @audioRecordingBrowserUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Recording is not supported in the browser'**
  String get audioRecordingBrowserUnsupported;

  /// No description provided for @audioRecordingUseApp.
  ///
  /// In en, this message translates to:
  /// **'Use the app version to record'**
  String get audioRecordingUseApp;

  /// No description provided for @audioRecordingDraftRecoveryHint.
  ///
  /// In en, this message translates to:
  /// **'An unsaved recording draft was found. You can save it to the audio library.'**
  String get audioRecordingDraftRecoveryHint;

  /// No description provided for @audioRecordingRecording.
  ///
  /// In en, this message translates to:
  /// **'Recording ●'**
  String get audioRecordingRecording;

  /// No description provided for @audioRecordingPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused ||'**
  String get audioRecordingPaused;

  /// No description provided for @audioRecordingPreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing...'**
  String get audioRecordingPreparing;

  /// No description provided for @audioRecordingStart.
  ///
  /// In en, this message translates to:
  /// **'Start recording'**
  String get audioRecordingStart;

  /// No description provided for @audioRecordingPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get audioRecordingPause;

  /// No description provided for @audioRecordingStopping.
  ///
  /// In en, this message translates to:
  /// **'Stopping...'**
  String get audioRecordingStopping;

  /// No description provided for @audioRecordingStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get audioRecordingStop;

  /// No description provided for @audioRecordingResume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get audioRecordingResume;

  /// No description provided for @audioRecordingSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving...'**
  String get audioRecordingSaving;

  /// No description provided for @audioRecordingSave.
  ///
  /// In en, this message translates to:
  /// **'Save recording'**
  String get audioRecordingSave;

  /// No description provided for @audioRecordingRecordAgain.
  ///
  /// In en, this message translates to:
  /// **'Record again'**
  String get audioRecordingRecordAgain;

  /// No description provided for @audioRecordingWaveformPaused.
  ///
  /// In en, this message translates to:
  /// **'Recording paused; waveform is frozen'**
  String get audioRecordingWaveformPaused;

  /// No description provided for @audioRecordingWaveformLive.
  ///
  /// In en, this message translates to:
  /// **'Live audio waveform'**
  String get audioRecordingWaveformLive;

  /// No description provided for @audioSeparationTitle.
  ///
  /// In en, this message translates to:
  /// **'Video audio separation'**
  String get audioSeparationTitle;

  /// No description provided for @audioSeparationChooseVideoSource.
  ///
  /// In en, this message translates to:
  /// **'Choose video source'**
  String get audioSeparationChooseVideoSource;

  /// No description provided for @audioSeparationChooseAppAlbum.
  ///
  /// In en, this message translates to:
  /// **'Choose from app library'**
  String get audioSeparationChooseAppAlbum;

  /// No description provided for @audioSeparationChooseSavedVideoSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a saved video from the app'**
  String get audioSeparationChooseSavedVideoSubtitle;

  /// No description provided for @audioSeparationChooseSystemAlbum.
  ///
  /// In en, this message translates to:
  /// **'Choose from system storage'**
  String get audioSeparationChooseSystemAlbum;

  /// No description provided for @audioSeparationChooseDeviceVideoSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a video file from device storage'**
  String get audioSeparationChooseDeviceVideoSubtitle;

  /// No description provided for @audioSeparationChooseVideoFailure.
  ///
  /// In en, this message translates to:
  /// **'Failed to choose video: {error}'**
  String audioSeparationChooseVideoFailure(String error);

  /// No description provided for @audioSeparationTaskFailurePrefix.
  ///
  /// In en, this message translates to:
  /// **'Audio extraction failed: '**
  String get audioSeparationTaskFailurePrefix;

  /// No description provided for @audioSeparationEngineMissing.
  ///
  /// In en, this message translates to:
  /// **'Audio separation engine not detected'**
  String get audioSeparationEngineMissing;

  /// No description provided for @audioSeparationEngineMissingHelp.
  ///
  /// In en, this message translates to:
  /// **'Restart the app or check that its resources are complete.'**
  String get audioSeparationEngineMissingHelp;

  /// No description provided for @audioSeparationNoVideoSelected.
  ///
  /// In en, this message translates to:
  /// **'No video selected'**
  String get audioSeparationNoVideoSelected;

  /// No description provided for @audioSeparationSupportedFormatsHint.
  ///
  /// In en, this message translates to:
  /// **'Supported formats: mp4, mov, m4v, 3gp'**
  String get audioSeparationSupportedFormatsHint;

  /// No description provided for @audioSeparationSuccess.
  ///
  /// In en, this message translates to:
  /// **'Audio extracted and saved to the audio library'**
  String get audioSeparationSuccess;

  /// No description provided for @audioSeparationView.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get audioSeparationView;

  /// No description provided for @audioSeparationSelectedVideoCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Selected {count} video} other{Selected {count} videos}}'**
  String audioSeparationSelectedVideoCount(int count);

  /// No description provided for @audioSeparationExtracting.
  ///
  /// In en, this message translates to:
  /// **'Extracting...'**
  String get audioSeparationExtracting;

  /// No description provided for @audioSeparationExtractAudio.
  ///
  /// In en, this message translates to:
  /// **'Extract audio'**
  String get audioSeparationExtractAudio;

  /// No description provided for @audioSeparationSaveTo.
  ///
  /// In en, this message translates to:
  /// **'Save to'**
  String get audioSeparationSaveTo;

  /// No description provided for @audioSeparationChooseSaveFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose save folder'**
  String get audioSeparationChooseSaveFolder;

  /// No description provided for @audioSeparationCannotReadVideoFile.
  ///
  /// In en, this message translates to:
  /// **'Unable to read video file'**
  String get audioSeparationCannotReadVideoFile;

  /// No description provided for @audioSeparationChooseVideoFileFailure.
  ///
  /// In en, this message translates to:
  /// **'Failed to select video file: {error}'**
  String audioSeparationChooseVideoFileFailure(String error);

  /// No description provided for @audioSeparationUnknownFormat.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get audioSeparationUnknownFormat;

  /// No description provided for @audioSeparationUnsupportedFormats.
  ///
  /// In en, this message translates to:
  /// **'Unsupported formats: {formats}. Supported formats: MP4, MOV, M4V, 3GP.'**
  String audioSeparationUnsupportedFormats(String formats);

  /// No description provided for @audioSeparationEngineUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Audio separation engine is unavailable.'**
  String get audioSeparationEngineUnavailable;

  /// No description provided for @backgroundOptimizationTitle.
  ///
  /// In en, this message translates to:
  /// **'Background Optimization'**
  String get backgroundOptimizationTitle;

  /// No description provided for @backgroundOptimizationEnvironment.
  ///
  /// In en, this message translates to:
  /// **'System Environment'**
  String get backgroundOptimizationEnvironment;

  /// No description provided for @backgroundOptimizationChecks.
  ///
  /// In en, this message translates to:
  /// **'Background Service Status'**
  String get backgroundOptimizationChecks;

  /// No description provided for @backgroundOptimizationKeepAliveStrategies.
  ///
  /// In en, this message translates to:
  /// **'Keep-Alive Strategies'**
  String get backgroundOptimizationKeepAliveStrategies;

  /// No description provided for @backgroundOptimizationDetecting.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get backgroundOptimizationDetecting;

  /// No description provided for @backgroundOptimizationUnsupportedStatus.
  ///
  /// In en, this message translates to:
  /// **'Background services are not supported on this platform'**
  String get backgroundOptimizationUnsupportedStatus;

  /// No description provided for @backgroundOptimizationServiceRunning.
  ///
  /// In en, this message translates to:
  /// **'Background service is running'**
  String get backgroundOptimizationServiceRunning;

  /// No description provided for @backgroundOptimizationServiceStopped.
  ///
  /// In en, this message translates to:
  /// **'Background service is not running'**
  String get backgroundOptimizationServiceStopped;

  /// No description provided for @backgroundOptimizationServiceCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not check background service status'**
  String get backgroundOptimizationServiceCheckFailed;

  /// No description provided for @backgroundOptimizationDesktopTrayUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The desktop tray is unavailable. Closing the window will exit the app.'**
  String get backgroundOptimizationDesktopTrayUnavailable;

  /// No description provided for @backgroundOptimizationDesktopCloseExits.
  ///
  /// In en, this message translates to:
  /// **'The app exits when the desktop window closes'**
  String get backgroundOptimizationDesktopCloseExits;

  /// No description provided for @backgroundOptimizationDesktopTrayKeepsAlive.
  ///
  /// In en, this message translates to:
  /// **'The desktop tray keeps the app running'**
  String get backgroundOptimizationDesktopTrayKeepsAlive;

  /// No description provided for @backgroundOptimizationStartFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not start the service'**
  String get backgroundOptimizationStartFailed;

  /// No description provided for @backgroundOptimizationStopFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not stop the service'**
  String get backgroundOptimizationStopFailed;

  /// No description provided for @backgroundOptimizationRestartFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not restart the service'**
  String get backgroundOptimizationRestartFailed;

  /// No description provided for @backgroundOptimizationStopService.
  ///
  /// In en, this message translates to:
  /// **'Stop Service'**
  String get backgroundOptimizationStopService;

  /// No description provided for @backgroundOptimizationRestartService.
  ///
  /// In en, this message translates to:
  /// **'Restart Service'**
  String get backgroundOptimizationRestartService;

  /// No description provided for @backgroundOptimizationStartService.
  ///
  /// In en, this message translates to:
  /// **'Start Service'**
  String get backgroundOptimizationStartService;

  /// No description provided for @backgroundOptimizationRedetect.
  ///
  /// In en, this message translates to:
  /// **'Check Again'**
  String get backgroundOptimizationRedetect;

  /// No description provided for @backgroundOptimizationUnsupportedControl.
  ///
  /// In en, this message translates to:
  /// **'Background service controls are not supported on this platform.'**
  String get backgroundOptimizationUnsupportedControl;

  /// No description provided for @backgroundOptimizationCheckingBattery.
  ///
  /// In en, this message translates to:
  /// **'Checking battery optimization status…'**
  String get backgroundOptimizationCheckingBattery;

  /// No description provided for @backgroundOptimizationBatteryIgnored.
  ///
  /// In en, this message translates to:
  /// **'Battery optimization is disabled for this app'**
  String get backgroundOptimizationBatteryIgnored;

  /// No description provided for @backgroundOptimizationBatteryMayKill.
  ///
  /// In en, this message translates to:
  /// **'Battery optimization is enabled — background activity may be stopped'**
  String get backgroundOptimizationBatteryMayKill;

  /// No description provided for @backgroundOptimizationIgnoreBattery.
  ///
  /// In en, this message translates to:
  /// **'Disable Battery Optimization'**
  String get backgroundOptimizationIgnoreBattery;

  /// No description provided for @backgroundOptimizationExactAlarm.
  ///
  /// In en, this message translates to:
  /// **'Allow Exact Alarms (more reliable background activity)'**
  String get backgroundOptimizationExactAlarm;

  /// No description provided for @backgroundOptimizationWatchdogTitle.
  ///
  /// In en, this message translates to:
  /// **'AlarmManager Watchdog'**
  String get backgroundOptimizationWatchdogTitle;

  /// No description provided for @backgroundOptimizationWatchdogDetail.
  ///
  /// In en, this message translates to:
  /// **'When enabled, Android checks the background service every 5 minutes using a native alarm. If the system kills the process, the alarm restarts it.\n\nThe alarm still works while the device is in Doze mode and is rescheduled after a reboot.\n\nRecommended for users who rely heavily on background tasks.\nBattery impact: very low; the device wakes briefly for each check.'**
  String get backgroundOptimizationWatchdogDetail;

  /// No description provided for @backgroundOptimizationSaveWatchdogFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the watchdog setting; it was not changed'**
  String get backgroundOptimizationSaveWatchdogFailed;

  /// No description provided for @backgroundOptimizationWatchdogActivationFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not activate the watchdog; background service status is unconfirmed'**
  String get backgroundOptimizationWatchdogActivationFailed;

  /// No description provided for @backgroundOptimizationColdStartTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore Service on App Launch'**
  String get backgroundOptimizationColdStartTitle;

  /// No description provided for @backgroundOptimizationColdStartDetail.
  ///
  /// In en, this message translates to:
  /// **'When enabled, the app checks for and restores a previously running background service each time it opens.\n\nIf the system or user stops the app process, the background service restarts the next time you open the app.\n\nRecommended for all users.\nBattery impact: none; the app checks only once at launch.'**
  String get backgroundOptimizationColdStartDetail;

  /// No description provided for @backgroundOptimizationSaveColdStartFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the launch recovery setting; it was not changed'**
  String get backgroundOptimizationSaveColdStartFailed;

  /// No description provided for @backgroundOptimizationBatteryReminderTitle.
  ///
  /// In en, this message translates to:
  /// **'Battery Optimization Reminder'**
  String get backgroundOptimizationBatteryReminderTitle;

  /// No description provided for @backgroundOptimizationBatteryReminderDetail.
  ///
  /// In en, this message translates to:
  /// **'When enabled, this page shows the battery optimization status. If the app is not on the battery exemption list, you can open system settings to exempt it.\n\nAndroid battery optimization (Doze) limits background apps. Adding this app to the exemption list prevents the system from stopping it to save power.\n\nTurning this off only hides the reminder card; it does not change the app’s battery exemption.'**
  String get backgroundOptimizationBatteryReminderDetail;

  /// No description provided for @backgroundOptimizationStrategyIntro.
  ///
  /// In en, this message translates to:
  /// **'These strategies can be enabled independently. They are all on by default for the most reliable background activity. Turning one off affects only that strategy, not the background service itself.'**
  String get backgroundOptimizationStrategyIntro;

  /// No description provided for @backgroundOptimizationIosNoteTitle.
  ///
  /// In en, this message translates to:
  /// **'iOS Background Tasks'**
  String get backgroundOptimizationIosNoteTitle;

  /// No description provided for @backgroundOptimizationIosSupported.
  ///
  /// In en, this message translates to:
  /// **'This version of iOS (26 or later) supports ongoing background tasks. Tasks usually continue when you switch apps or lock the screen, though the system may stop them when resources are low. You can view progress on the Lock Screen.'**
  String get backgroundOptimizationIosSupported;

  /// No description provided for @backgroundOptimizationIosUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This app build does not yet provide ongoing background tasks. While a task is running, return to the app every few minutes (about every 5–10 minutes; timing depends on iOS) to refresh its background time and prevent suspension.'**
  String get backgroundOptimizationIosUnsupported;

  /// No description provided for @backgroundOptimizationIosWarning.
  ///
  /// In en, this message translates to:
  /// **'On every iOS version, do not swipe Stroom away in the app switcher. Doing so immediately stops all running tasks.'**
  String get backgroundOptimizationIosWarning;

  /// No description provided for @backgroundOptimizationDesktopIntro.
  ///
  /// In en, this message translates to:
  /// **'Desktop systems do not have the mobile platforms’ process keep-alive mechanism, but the app can continue running after its window closes.'**
  String get backgroundOptimizationDesktopIntro;

  /// No description provided for @backgroundOptimizationCloseMinimizeTitle.
  ///
  /// In en, this message translates to:
  /// **'Minimize on Window Close'**
  String get backgroundOptimizationCloseMinimizeTitle;

  /// No description provided for @backgroundOptimizationCloseMinimizeDetail.
  ///
  /// In en, this message translates to:
  /// **'When enabled, clicking the window’s close button hides the app in the system tray instead of exiting. Background tasks continue running.\n\nRestore the window from the tray icon or its “Show Main Window” menu item. To exit, use the “Quit App” button below.\n\nRecommended for all desktop users.'**
  String get backgroundOptimizationCloseMinimizeDetail;

  /// No description provided for @backgroundOptimizationQuitApp.
  ///
  /// In en, this message translates to:
  /// **'Quit App'**
  String get backgroundOptimizationQuitApp;

  /// No description provided for @backgroundOptimizationGotIt.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get backgroundOptimizationGotIt;

  /// No description provided for @backgroundOptimizationWebNoteTitle.
  ///
  /// In en, this message translates to:
  /// **'Web Background Tasks'**
  String get backgroundOptimizationWebNoteTitle;

  /// No description provided for @backgroundOptimizationWebNote.
  ///
  /// In en, this message translates to:
  /// **'Browsers cannot keep apps running in the background. Closing or refreshing this tab, or the browser freezing an inactive background tab, immediately stops running tasks. Keep the Stroom tab open and in the foreground while tasks run.'**
  String get backgroundOptimizationWebNote;

  /// No description provided for @backgroundOptimizationTutorial.
  ///
  /// In en, this message translates to:
  /// **'Platform Guides'**
  String get backgroundOptimizationTutorial;

  /// No description provided for @backgroundOptimizationTutorialDescription.
  ///
  /// In en, this message translates to:
  /// **'View background optimization guides for each platform'**
  String get backgroundOptimizationTutorialDescription;

  /// No description provided for @backgroundOptimizationServiceCheckingDescription.
  ///
  /// In en, this message translates to:
  /// **'Checking background service status…'**
  String get backgroundOptimizationServiceCheckingDescription;

  /// No description provided for @backgroundOptimizationServiceUnknown.
  ///
  /// In en, this message translates to:
  /// **'Background service status is unknown. Check again to confirm whether the service is running.'**
  String get backgroundOptimizationServiceUnknown;

  /// No description provided for @backgroundOptimizationServiceRunningDescription.
  ///
  /// In en, this message translates to:
  /// **'The background service is running. Tasks can continue in the background.'**
  String get backgroundOptimizationServiceRunningDescription;

  /// No description provided for @backgroundOptimizationWebServiceUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Background services are not supported in web browsers. Keep this page open to continue tasks.'**
  String get backgroundOptimizationWebServiceUnsupported;

  /// No description provided for @backgroundOptimizationLinuxTrayUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The desktop tray is unavailable (Linux builds require libayatana-appindicator3-dev). Closing the window will exit the app.'**
  String get backgroundOptimizationLinuxTrayUnavailable;

  /// No description provided for @backgroundOptimizationDesktopTrayUnavailableDescription.
  ///
  /// In en, this message translates to:
  /// **'The desktop tray is unavailable. Closing the window will exit the app.'**
  String get backgroundOptimizationDesktopTrayUnavailableDescription;

  /// No description provided for @backgroundOptimizationDesktopExitDescription.
  ///
  /// In en, this message translates to:
  /// **'The app is set to exit when the desktop window closes. It will follow the existing exit confirmation flow and will not continue running in the tray.'**
  String get backgroundOptimizationDesktopExitDescription;

  /// No description provided for @backgroundOptimizationLinuxTrayDescription.
  ///
  /// In en, this message translates to:
  /// **'The desktop tray is enabled. Closing the window hides the app in the system tray, where it continues running. Select “Show Main Window” in the tray menu to restore it. To exit completely, select “Quit Stroom” from the tray menu.'**
  String get backgroundOptimizationLinuxTrayDescription;

  /// No description provided for @backgroundOptimizationDesktopTrayDescription.
  ///
  /// In en, this message translates to:
  /// **'The desktop tray is enabled. Closing the window minimizes the app to the system tray, where it continues running. Click the tray icon or select “Show Main Window” from its menu to restore the window. To exit completely, select “Quit Stroom” from the tray menu.'**
  String get backgroundOptimizationDesktopTrayDescription;

  /// No description provided for @backgroundOptimizationServiceNotRunningDescription.
  ///
  /// In en, this message translates to:
  /// **'The background service is not running. Select “Start Service” below, or view the platform guides to learn how to optimize background activity.'**
  String get backgroundOptimizationServiceNotRunningDescription;

  /// No description provided for @notificationSettingsPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Notification Permission Settings'**
  String get notificationSettingsPageTitle;

  /// No description provided for @notificationSettingsWebUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Notifications are not supported in web browsers'**
  String get notificationSettingsWebUnsupported;

  /// No description provided for @notificationSettingsChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get notificationSettingsChecking;

  /// No description provided for @notificationSettingsPermissionGranted.
  ///
  /// In en, this message translates to:
  /// **'Notification permission granted'**
  String get notificationSettingsPermissionGranted;

  /// No description provided for @notificationSettingsPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Notification permission not granted'**
  String get notificationSettingsPermissionDenied;

  /// No description provided for @notificationSettingsPermissionRestricted.
  ///
  /// In en, this message translates to:
  /// **'Notification permission restricted'**
  String get notificationSettingsPermissionRestricted;

  /// No description provided for @notificationSettingsPermissionBlocked.
  ///
  /// In en, this message translates to:
  /// **'Notification permission permanently blocked'**
  String get notificationSettingsPermissionBlocked;

  /// No description provided for @notificationSettingsPermissionProvisional.
  ///
  /// In en, this message translates to:
  /// **'Provisional notification permission'**
  String get notificationSettingsPermissionProvisional;

  /// No description provided for @notificationSettingsWebGuide.
  ///
  /// In en, this message translates to:
  /// **'System notifications are not supported in web browsers.'**
  String get notificationSettingsWebGuide;

  /// No description provided for @notificationSettingsCheckingPermission.
  ///
  /// In en, this message translates to:
  /// **'Checking notification permission…'**
  String get notificationSettingsCheckingPermission;

  /// No description provided for @notificationSettingsPermissionGrantedGuide.
  ///
  /// In en, this message translates to:
  /// **'Notification permission is granted. You can enable task completion notifications to receive system alerts when a task completes or fails.'**
  String get notificationSettingsPermissionGrantedGuide;

  /// No description provided for @notificationSettingsPermissionDeniedGuide.
  ///
  /// In en, this message translates to:
  /// **'Notification permission has not been granted. Select the button below to request permission, or enable notifications for Stroom in system settings.'**
  String get notificationSettingsPermissionDeniedGuide;

  /// No description provided for @notificationSettingsPermissionRestrictedGuide.
  ///
  /// In en, this message translates to:
  /// **'Notification permission is restricted by the system, for example by parental controls. Check Stroom’s notification settings in system settings.'**
  String get notificationSettingsPermissionRestrictedGuide;

  /// No description provided for @notificationSettingsEnvironment.
  ///
  /// In en, this message translates to:
  /// **'System Environment'**
  String get notificationSettingsEnvironment;

  /// No description provided for @notificationSettingsPermissionSection.
  ///
  /// In en, this message translates to:
  /// **'Notification Permission'**
  String get notificationSettingsPermissionSection;

  /// No description provided for @notificationSettingsPlatformGuides.
  ///
  /// In en, this message translates to:
  /// **'Platform Guide'**
  String get notificationSettingsPlatformGuides;

  /// No description provided for @notificationSettingsGuideIntro.
  ///
  /// In en, this message translates to:
  /// **'Follow these steps for your operating system to enable notifications for Stroom.'**
  String get notificationSettingsGuideIntro;

  /// No description provided for @notificationSettingsTaskCompleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Task Completion Notifications'**
  String get notificationSettingsTaskCompleteTitle;

  /// No description provided for @notificationSettingsTaskCompleteDescription.
  ///
  /// In en, this message translates to:
  /// **'Send a notification when a task completes or fails'**
  String get notificationSettingsTaskCompleteDescription;

  /// No description provided for @notificationSettingsCheckAgain.
  ///
  /// In en, this message translates to:
  /// **'Check Again'**
  String get notificationSettingsCheckAgain;

  /// No description provided for @notificationSettingsOpenSystemSettings.
  ///
  /// In en, this message translates to:
  /// **'Open System Settings'**
  String get notificationSettingsOpenSystemSettings;

  /// No description provided for @notificationSettingsRequestPermission.
  ///
  /// In en, this message translates to:
  /// **'Request Permission'**
  String get notificationSettingsRequestPermission;

  /// No description provided for @notificationSettingsGuideUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Notification setup guides are not available for this platform.'**
  String get notificationSettingsGuideUnsupported;

  /// No description provided for @notificationSettingsUsageReason.
  ///
  /// In en, this message translates to:
  /// **'To send notifications when tasks complete'**
  String get notificationSettingsUsageReason;

  /// No description provided for @notificationSettingsAndroidEnableTitle.
  ///
  /// In en, this message translates to:
  /// **'Enable Notifications'**
  String get notificationSettingsAndroidEnableTitle;

  /// No description provided for @notificationSettingsAndroidEnableDescription.
  ///
  /// In en, this message translates to:
  /// **'Go to Settings → Apps → Stroom → Notification Management and allow notifications. If you cannot find Stroom, make sure it is installed. If notifications are disabled, turn them on.'**
  String get notificationSettingsAndroidEnableDescription;

  /// No description provided for @notificationSettingsAndroidDndTitle.
  ///
  /// In en, this message translates to:
  /// **'Check Do Not Disturb'**
  String get notificationSettingsAndroidDndTitle;

  /// No description provided for @notificationSettingsAndroidDndDescription.
  ///
  /// In en, this message translates to:
  /// **'Go to Settings → Sound & Vibration → Do Not Disturb. Make sure it is off or that Stroom notifications are allowed.'**
  String get notificationSettingsAndroidDndDescription;

  /// No description provided for @notificationSettingsAndroidPopupTitle.
  ///
  /// In en, this message translates to:
  /// **'Allow Notifications to Pop Up'**
  String get notificationSettingsAndroidPopupTitle;

  /// No description provided for @notificationSettingsAndroidPopupDescription.
  ///
  /// In en, this message translates to:
  /// **'Some Android systems, such as MIUI, EMUI, and ColorOS, require “Allow notifications” and “Allow pop-ups” to be enabled in App Info. Also consider turning off “Notification filtering” or “Smart notifications” for the app.'**
  String get notificationSettingsAndroidPopupDescription;

  /// No description provided for @notificationSettingsReturnTitle.
  ///
  /// In en, this message translates to:
  /// **'Return to This Page'**
  String get notificationSettingsReturnTitle;

  /// No description provided for @notificationSettingsAndroidReturnDescription.
  ///
  /// In en, this message translates to:
  /// **'After changing these settings, select “Check Again” to confirm the permission status. When permission is granted, you can enable task completion notifications.'**
  String get notificationSettingsAndroidReturnDescription;

  /// No description provided for @notificationSettingsIosEnableDescription.
  ///
  /// In en, this message translates to:
  /// **'Go to Settings → Notifications → Stroom and turn on “Allow Notifications”. Also enable Banners and Notification Center to stay up to date on task status.'**
  String get notificationSettingsIosEnableDescription;

  /// No description provided for @notificationSettingsIosFocusTitle.
  ///
  /// In en, this message translates to:
  /// **'Turn Off Focus'**
  String get notificationSettingsIosFocusTitle;

  /// No description provided for @notificationSettingsIosFocusDescription.
  ///
  /// In en, this message translates to:
  /// **'Go to Settings → Focus. Make sure Focus is off or add Stroom to the list of allowed apps. Focus can silence app notifications.'**
  String get notificationSettingsIosFocusDescription;

  /// No description provided for @notificationSettingsIosReturnDescription.
  ///
  /// In en, this message translates to:
  /// **'After changing these settings, select “Check Again” to confirm the permission status. On iOS, notification permission usually must be enabled manually in system settings.'**
  String get notificationSettingsIosReturnDescription;

  /// No description provided for @notificationSettingsWindowsEnableTitle.
  ///
  /// In en, this message translates to:
  /// **'Enable System Notifications'**
  String get notificationSettingsWindowsEnableTitle;

  /// No description provided for @notificationSettingsWindowsEnableDescription.
  ///
  /// In en, this message translates to:
  /// **'Go to Settings → System → Notifications & actions and turn on “Get notifications from apps and other senders”. Find Stroom in the app list below and make sure its notifications are on.'**
  String get notificationSettingsWindowsEnableDescription;

  /// No description provided for @notificationSettingsWindowsFocusTitle.
  ///
  /// In en, this message translates to:
  /// **'Add a Focus Assist Exception'**
  String get notificationSettingsWindowsFocusTitle;

  /// No description provided for @notificationSettingsWindowsFocusDescription.
  ///
  /// In en, this message translates to:
  /// **'Go to Settings → System → Focus Assist. Add Stroom to “Priority only” or turn Focus Assist off; Focus Assist can silence notifications.'**
  String get notificationSettingsWindowsFocusDescription;

  /// No description provided for @notificationSettingsMacEnableTitle.
  ///
  /// In en, this message translates to:
  /// **'Enable Notifications'**
  String get notificationSettingsMacEnableTitle;

  /// No description provided for @notificationSettingsMacEnableDescription.
  ///
  /// In en, this message translates to:
  /// **'Go to System Settings → Notifications → Stroom and turn on “Allow Notifications”. Also enable Banners and Notification Center.'**
  String get notificationSettingsMacEnableDescription;

  /// No description provided for @notificationSettingsMacFocusDescription.
  ///
  /// In en, this message translates to:
  /// **'Go to System Settings → Focus. Make sure Focus is off or add Stroom to the list of allowed apps.'**
  String get notificationSettingsMacFocusDescription;

  /// No description provided for @notificationSettingsLinuxDesktopTitle.
  ///
  /// In en, this message translates to:
  /// **'Check Desktop Notification Settings'**
  String get notificationSettingsLinuxDesktopTitle;

  /// No description provided for @notificationSettingsLinuxDesktopDescription.
  ///
  /// In en, this message translates to:
  /// **'Depending on your desktop environment (GNOME, KDE, XFCE, etc.), go to System Settings → Notifications, find Stroom, and make sure notifications are on.'**
  String get notificationSettingsLinuxDesktopDescription;

  /// No description provided for @notificationSettingsLinuxDaemonTitle.
  ///
  /// In en, this message translates to:
  /// **'Check the Notification Daemon'**
  String get notificationSettingsLinuxDaemonTitle;

  /// No description provided for @notificationSettingsLinuxDaemonDescription.
  ///
  /// In en, this message translates to:
  /// **'Linux desktop environments need a notification daemon, such as notify-osd or dunst, to show system notifications. Make sure one is installed and running.'**
  String get notificationSettingsLinuxDaemonDescription;

  /// No description provided for @backupRestorePageTitle.
  ///
  /// In en, this message translates to:
  /// **'Backup and Restore'**
  String get backupRestorePageTitle;

  /// No description provided for @backupRestoreSelectBackupCategory.
  ///
  /// In en, this message translates to:
  /// **'Select at least one data category to back up'**
  String get backupRestoreSelectBackupCategory;

  /// No description provided for @backupRestorePreparingData.
  ///
  /// In en, this message translates to:
  /// **'Preparing data…'**
  String get backupRestorePreparingData;

  /// No description provided for @backupRestoreExportingBackup.
  ///
  /// In en, this message translates to:
  /// **'Exporting backup'**
  String get backupRestoreExportingBackup;

  /// No description provided for @backupRestoreCollectingDatabase.
  ///
  /// In en, this message translates to:
  /// **'Collecting database records…'**
  String get backupRestoreCollectingDatabase;

  /// No description provided for @backupRestoreProcessingSettings.
  ///
  /// In en, this message translates to:
  /// **'Processing settings…'**
  String get backupRestoreProcessingSettings;

  /// No description provided for @backupRestoreAddingTasks.
  ///
  /// In en, this message translates to:
  /// **'Adding task files…'**
  String get backupRestoreAddingTasks;

  /// No description provided for @backupRestoreAddingPictures.
  ///
  /// In en, this message translates to:
  /// **'Adding image files…'**
  String get backupRestoreAddingPictures;

  /// No description provided for @backupRestoreAddingAudio.
  ///
  /// In en, this message translates to:
  /// **'Adding audio files…'**
  String get backupRestoreAddingAudio;

  /// No description provided for @backupRestoreAddingVideo.
  ///
  /// In en, this message translates to:
  /// **'Adding video files…'**
  String get backupRestoreAddingVideo;

  /// No description provided for @backupRestoreAddingText.
  ///
  /// In en, this message translates to:
  /// **'Adding text files…'**
  String get backupRestoreAddingText;

  /// No description provided for @backupRestoreAddingChat.
  ///
  /// In en, this message translates to:
  /// **'Adding chat history and attachments…'**
  String get backupRestoreAddingChat;

  /// No description provided for @backupRestoreCompressing.
  ///
  /// In en, this message translates to:
  /// **'Compressing archive…'**
  String get backupRestoreCompressing;

  /// No description provided for @backupRestoreCompleted.
  ///
  /// In en, this message translates to:
  /// **'Complete'**
  String get backupRestoreCompleted;

  /// No description provided for @backupRestoreSelectRestoreCategory.
  ///
  /// In en, this message translates to:
  /// **'Select at least one data category to restore'**
  String get backupRestoreSelectRestoreCategory;

  /// No description provided for @backupRestoreConfirmRestore.
  ///
  /// In en, this message translates to:
  /// **'Confirm Restore'**
  String get backupRestoreConfirmRestore;

  /// No description provided for @backupRestoreSelectedCategories.
  ///
  /// In en, this message translates to:
  /// **'Selected data categories:'**
  String get backupRestoreSelectedCategories;

  /// No description provided for @backupRestoreRestoreInfo.
  ///
  /// In en, this message translates to:
  /// **'Selected categories found in the backup will be restored to this device. All categories except built-in browser cookies replace the corresponding local data. Cookies are written by domain, name, and path; local cookies not included in the backup are preserved. Unselected categories and categories missing from the backup remain unchanged. Missing categories are skipped with a notice.'**
  String get backupRestoreRestoreInfo;

  /// No description provided for @backupRestoreRestartNotice.
  ///
  /// In en, this message translates to:
  /// **'Restart the app after restoring for the changes to take effect. Make sure your current work is saved.'**
  String get backupRestoreRestartNotice;

  /// No description provided for @backupRestoreCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get backupRestoreCancel;

  /// No description provided for @backupRestoreConfirmRestoreButton.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get backupRestoreConfirmRestoreButton;

  /// No description provided for @backupRestoreIncompleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore Incomplete'**
  String get backupRestoreIncompleteTitle;

  /// No description provided for @backupRestoreIncompleteMessage.
  ///
  /// In en, this message translates to:
  /// **'Data could not be fully restored and some data may have been cleared. Restart the app and try again.'**
  String get backupRestoreIncompleteMessage;

  /// No description provided for @backupRestoreSelectClearCategory.
  ///
  /// In en, this message translates to:
  /// **'Select at least one data category to clear'**
  String get backupRestoreSelectClearCategory;

  /// No description provided for @backupRestoreClearingData.
  ///
  /// In en, this message translates to:
  /// **'Clearing Data'**
  String get backupRestoreClearingData;

  /// No description provided for @backupRestoreDeletingCategories.
  ///
  /// In en, this message translates to:
  /// **'Deleting selected data categories…'**
  String get backupRestoreDeletingCategories;

  /// No description provided for @backupRestoreClearedTitle.
  ///
  /// In en, this message translates to:
  /// **'Data Cleared'**
  String get backupRestoreClearedTitle;

  /// No description provided for @backupRestorePartiallyClearedTitle.
  ///
  /// In en, this message translates to:
  /// **'Some Data Cleared'**
  String get backupRestorePartiallyClearedTitle;

  /// No description provided for @backupRestoreClearedMessage.
  ///
  /// In en, this message translates to:
  /// **'Selected data was cleared. Restart the app for the changes to take effect.'**
  String get backupRestoreClearedMessage;

  /// No description provided for @backupRestorePartialClearMessage.
  ///
  /// In en, this message translates to:
  /// **'Other selected data was cleared. This platform cannot fully clear built-in browser website storage (localStorage, IndexedDB, etc.), so browser data that could not be cleared remains. Restart the app for the cleared data to take effect.'**
  String get backupRestorePartialClearMessage;

  /// No description provided for @backupRestoreClearFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not clear data: {error}'**
  String backupRestoreClearFailed(String error);

  /// No description provided for @backupRestoreClearIncompleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear Incomplete'**
  String get backupRestoreClearIncompleteTitle;

  /// No description provided for @backupRestoreClearIncompleteMessage.
  ///
  /// In en, this message translates to:
  /// **'Some data could not be cleared. Restart the app and try clearing it again.'**
  String get backupRestoreClearIncompleteMessage;

  /// No description provided for @backupRestoreAnkiExportSuccess.
  ///
  /// In en, this message translates to:
  /// **'Anki deck exported to: {path}'**
  String backupRestoreAnkiExportSuccess(String path);

  /// No description provided for @backupRestoreExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed: {error}'**
  String backupRestoreExportFailed(String error);

  /// No description provided for @backupRestoreApkgRequired.
  ///
  /// In en, this message translates to:
  /// **'Select an .apkg file'**
  String get backupRestoreApkgRequired;

  /// No description provided for @backupRestoreImportFailed.
  ///
  /// In en, this message translates to:
  /// **'Import failed: {error}'**
  String backupRestoreImportFailed(String error);

  /// No description provided for @backupServiceExportSavedTo.
  ///
  /// In en, this message translates to:
  /// **'Backup saved to: {location}'**
  String backupServiceExportSavedTo(String location);

  /// No description provided for @backupServiceExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Backup failed: {error}'**
  String backupServiceExportFailed(String error);

  /// No description provided for @backupServiceRestoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Restore failed: {error}'**
  String backupServiceRestoreFailed(String error);

  /// No description provided for @backupServiceNoBackupFolderSelected.
  ///
  /// In en, this message translates to:
  /// **'No backup folder has been selected. Authorize one during startup.'**
  String get backupServiceNoBackupFolderSelected;

  /// No description provided for @backupRestoreRestoreSuccessTitle.
  ///
  /// In en, this message translates to:
  /// **'Data Restored'**
  String get backupRestoreRestoreSuccessTitle;

  /// No description provided for @backupRestoreRestoredMessage.
  ///
  /// In en, this message translates to:
  /// **'Data was restored from the backup. Restart the app to use the restored data.'**
  String get backupRestoreRestoredMessage;

  /// No description provided for @backupRestoreExitApp.
  ///
  /// In en, this message translates to:
  /// **'Quit App'**
  String get backupRestoreExitApp;

  /// No description provided for @backupRestoreRestartNow.
  ///
  /// In en, this message translates to:
  /// **'Restart Now'**
  String get backupRestoreRestartNow;

  /// No description provided for @backupRestoreSkippedTitle.
  ///
  /// In en, this message translates to:
  /// **'Some Data Skipped'**
  String get backupRestoreSkippedTitle;

  /// No description provided for @backupRestoreNothingRestoredTitle.
  ///
  /// In en, this message translates to:
  /// **'No Data Restored'**
  String get backupRestoreNothingRestoredTitle;

  /// No description provided for @backupRestoreGotIt.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get backupRestoreGotIt;

  /// No description provided for @backupRestoreSkippedCategories.
  ///
  /// In en, this message translates to:
  /// **'The backup did not confirm restorable content for these selected categories, so they were skipped and existing data was kept: {categories}.'**
  String backupRestoreSkippedCategories(String categories);

  /// No description provided for @backupRestoreSkippedTasksLegacy.
  ///
  /// In en, this message translates to:
  /// **'In older backups, an empty task file cannot distinguish an empty task list from tasks not exported by that platform. To avoid overwriting current tasks, the task category was skipped and existing data was kept.'**
  String get backupRestoreSkippedTasksLegacy;

  /// No description provided for @backupRestoreSkippedCookies.
  ///
  /// In en, this message translates to:
  /// **'The backup contains no built-in browser cookies to import, so this category was skipped and existing cookies were kept.'**
  String get backupRestoreSkippedCookies;

  /// No description provided for @backupRestoreSkippedWebsiteData.
  ///
  /// In en, this message translates to:
  /// **'The website storage directory in this older backup was skipped. Cookies can still be imported separately if the archive contains them and that category is selected.'**
  String get backupRestoreSkippedWebsiteData;

  /// No description provided for @backupRestoreApkgTitle.
  ///
  /// In en, this message translates to:
  /// **'Anki Deck'**
  String get backupRestoreApkgTitle;

  /// No description provided for @backupRestoreApkgInfoTitle.
  ///
  /// In en, this message translates to:
  /// **'Import or Export an Anki Deck'**
  String get backupRestoreApkgInfoTitle;

  /// No description provided for @backupRestoreApkgInfoMessage.
  ///
  /// In en, this message translates to:
  /// **'Includes card information only, not media'**
  String get backupRestoreApkgInfoMessage;

  /// No description provided for @backupRestoreApkgDescription.
  ///
  /// In en, this message translates to:
  /// **'Import or export Anki decks in .apkg format'**
  String get backupRestoreApkgDescription;

  /// No description provided for @backupRestoreExportingApkg.
  ///
  /// In en, this message translates to:
  /// **'Exporting…'**
  String get backupRestoreExportingApkg;

  /// No description provided for @backupRestoreExportApkg.
  ///
  /// In en, this message translates to:
  /// **'Export .apkg'**
  String get backupRestoreExportApkg;

  /// No description provided for @backupRestoreImportingApkg.
  ///
  /// In en, this message translates to:
  /// **'Importing…'**
  String get backupRestoreImportingApkg;

  /// No description provided for @backupRestoreImportApkg.
  ///
  /// In en, this message translates to:
  /// **'Import .apkg'**
  String get backupRestoreImportApkg;

  /// No description provided for @backupRestoreCategoryHeading.
  ///
  /// In en, this message translates to:
  /// **'Choose Data Categories to Back Up or Restore'**
  String get backupRestoreCategoryHeading;

  /// No description provided for @backupRestoreExporting.
  ///
  /// In en, this message translates to:
  /// **'Exporting…'**
  String get backupRestoreExporting;

  /// No description provided for @backupRestoreExportBackup.
  ///
  /// In en, this message translates to:
  /// **'Export Backup'**
  String get backupRestoreExportBackup;

  /// No description provided for @backupRestoreRestoring.
  ///
  /// In en, this message translates to:
  /// **'Restoring…'**
  String get backupRestoreRestoring;

  /// No description provided for @backupRestoreChooseBackup.
  ///
  /// In en, this message translates to:
  /// **'Choose Backup File and Restore'**
  String get backupRestoreChooseBackup;

  /// No description provided for @backupRestoreClearSelected.
  ///
  /// In en, this message translates to:
  /// **'Clear Selected Data'**
  String get backupRestoreClearSelected;

  /// No description provided for @backupRestoreClearDescription.
  ///
  /// In en, this message translates to:
  /// **'Clear the selected data categories directly without a backup file. Unselected categories will remain unchanged. This action cannot be undone.'**
  String get backupRestoreClearDescription;

  /// No description provided for @backupRestoreClearing.
  ///
  /// In en, this message translates to:
  /// **'Clearing…'**
  String get backupRestoreClearing;

  /// No description provided for @backupRestoreCategoryChat.
  ///
  /// In en, this message translates to:
  /// **'Chat History and Attachments'**
  String get backupRestoreCategoryChat;

  /// No description provided for @backupRestoreCategoryChatDescription.
  ///
  /// In en, this message translates to:
  /// **'Chat conversations, message content, and attachments'**
  String get backupRestoreCategoryChatDescription;

  /// No description provided for @backupRestoreCategorySettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get backupRestoreCategorySettings;

  /// No description provided for @backupRestoreCategorySettingsDescription.
  ///
  /// In en, this message translates to:
  /// **'App configuration, provider settings, and interface preferences'**
  String get backupRestoreCategorySettingsDescription;

  /// No description provided for @backupRestoreCategoryPictures.
  ///
  /// In en, this message translates to:
  /// **'Images'**
  String get backupRestoreCategoryPictures;

  /// No description provided for @backupRestoreCategoryPicturesDescription.
  ///
  /// In en, this message translates to:
  /// **'Photos and thumbnails'**
  String get backupRestoreCategoryPicturesDescription;

  /// No description provided for @backupRestoreCategoryAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get backupRestoreCategoryAudio;

  /// No description provided for @backupRestoreCategoryAudioDescription.
  ///
  /// In en, this message translates to:
  /// **'Speech synthesis and recordings'**
  String get backupRestoreCategoryAudioDescription;

  /// No description provided for @backupRestoreCategoryVideos.
  ///
  /// In en, this message translates to:
  /// **'Videos'**
  String get backupRestoreCategoryVideos;

  /// No description provided for @backupRestoreCategoryVideosDescription.
  ///
  /// In en, this message translates to:
  /// **'Video files'**
  String get backupRestoreCategoryVideosDescription;

  /// No description provided for @backupRestoreCategoryTexts.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get backupRestoreCategoryTexts;

  /// No description provided for @backupRestoreCategoryTextsDescription.
  ///
  /// In en, this message translates to:
  /// **'Text documents'**
  String get backupRestoreCategoryTextsDescription;

  /// No description provided for @backupRestoreCategoryTasks.
  ///
  /// In en, this message translates to:
  /// **'Tasks'**
  String get backupRestoreCategoryTasks;

  /// No description provided for @backupRestoreCategoryTasksDescription.
  ///
  /// In en, this message translates to:
  /// **'Background task records'**
  String get backupRestoreCategoryTasksDescription;

  /// No description provided for @backupRestoreCategoryAnki.
  ///
  /// In en, this message translates to:
  /// **'Anki Flashcard Data'**
  String get backupRestoreCategoryAnki;

  /// No description provided for @backupRestoreCategoryAnkiDescription.
  ///
  /// In en, this message translates to:
  /// **'Anki database'**
  String get backupRestoreCategoryAnkiDescription;

  /// No description provided for @backupRestoreAnkiDataInfoTitle.
  ///
  /// In en, this message translates to:
  /// **'Anki Flashcard Data'**
  String get backupRestoreAnkiDataInfoTitle;

  /// No description provided for @backupRestoreAnkiDataInfoMessage.
  ///
  /// In en, this message translates to:
  /// **'Backing up or restoring Anki flashcard data also includes card media in the collection.media directory.'**
  String get backupRestoreAnkiDataInfoMessage;

  /// No description provided for @backupRestoreAnkiDataInfoTooltip.
  ///
  /// In en, this message translates to:
  /// **'About Anki Flashcard Data'**
  String get backupRestoreAnkiDataInfoTooltip;

  /// No description provided for @backupRestoreCategoryBrowser.
  ///
  /// In en, this message translates to:
  /// **'Built-in Browser Data'**
  String get backupRestoreCategoryBrowser;

  /// No description provided for @backupRestoreCategoryBrowserDescription.
  ///
  /// In en, this message translates to:
  /// **'Backs up and restores cookies only; clearing also removes supported website storage'**
  String get backupRestoreCategoryBrowserDescription;

  /// No description provided for @backupRestoreViewInfo.
  ///
  /// In en, this message translates to:
  /// **'View information'**
  String get backupRestoreViewInfo;

  /// No description provided for @backupRestoreApkgInfoTooltip.
  ///
  /// In en, this message translates to:
  /// **'About Anki Deck Import and Export'**
  String get backupRestoreApkgInfoTooltip;

  /// No description provided for @backupRestoreConfirmClear.
  ///
  /// In en, this message translates to:
  /// **'Confirm Clear'**
  String get backupRestoreConfirmClear;

  /// No description provided for @backupRestoreClearCategoriesIntro.
  ///
  /// In en, this message translates to:
  /// **'The following data categories will be cleared without using a backup file:'**
  String get backupRestoreClearCategoriesIntro;

  /// No description provided for @backupRestoreBrowserClearUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This platform cannot fully clear built-in browser website storage (localStorage, IndexedDB, etc.). Confirming clears the other selected data; browser data that cannot be cleared will remain.'**
  String get backupRestoreBrowserClearUnsupported;

  /// No description provided for @backupRestoreUnselectedUnchanged.
  ///
  /// In en, this message translates to:
  /// **'Unselected categories will remain unchanged.'**
  String get backupRestoreUnselectedUnchanged;

  /// No description provided for @backupRestoreClearWarning.
  ///
  /// In en, this message translates to:
  /// **'This action cannot be undone. Restart the app after clearing for the changes to take effect.'**
  String get backupRestoreClearWarning;

  /// No description provided for @backupRestoreConfirmClearCountdown.
  ///
  /// In en, this message translates to:
  /// **'Clear ({seconds})'**
  String backupRestoreConfirmClearCountdown(int seconds);

  /// No description provided for @backgroundOptimizationBrowserEnvironment.
  ///
  /// In en, this message translates to:
  /// **'Browser environment'**
  String get backgroundOptimizationBrowserEnvironment;

  /// No description provided for @backupRestoreIntro.
  ///
  /// In en, this message translates to:
  /// **'Export selected data categories manually. During import, only selected categories found in the archive are restored. A missing category or required file is skipped with a notice, and unselected categories remain unchanged. You can also clear selected categories directly.'**
  String get backupRestoreIntro;

  /// No description provided for @backupRestoreOtherSelectedRestored.
  ///
  /// In en, this message translates to:
  /// **'The other selected data was restored. Restart the app for the changes to take effect.'**
  String get backupRestoreOtherSelectedRestored;

  /// No description provided for @notificationSettingsPermissionBlockedGuide.
  ///
  /// In en, this message translates to:
  /// **'Notifications are blocked. Open system settings and allow notifications for Stroom.'**
  String get notificationSettingsPermissionBlockedGuide;

  /// No description provided for @notificationSettingsPermissionBlockedAndroid.
  ///
  /// In en, this message translates to:
  /// **'Notifications are blocked. Go to System Settings → Apps → Stroom → Notification Management and allow notifications.'**
  String get notificationSettingsPermissionBlockedAndroid;

  /// No description provided for @notificationSettingsPermissionBlockedIos.
  ///
  /// In en, this message translates to:
  /// **'Notifications are blocked. Go to System Settings → Stroom → Notifications and allow notifications.'**
  String get notificationSettingsPermissionBlockedIos;

  /// User-facing text for the text preview or storage interface: textPreviewDiscardEditsTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard edits?'**
  String get textPreviewDiscardEditsTitle;

  /// User-facing text for the text preview or storage interface: textPreviewUnsavedChangesConfirm.
  ///
  /// In en, this message translates to:
  /// **'You have unsaved changes. Are you sure you want to discard them?'**
  String get textPreviewUnsavedChangesConfirm;

  /// User-facing text for the text preview or storage interface: textPreviewCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get textPreviewCancel;

  /// User-facing text for the text preview or storage interface: textPreviewDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get textPreviewDiscard;

  /// User-facing text for the text preview or storage interface: textPreviewFontSize.
  ///
  /// In en, this message translates to:
  /// **'Adjust font size'**
  String get textPreviewFontSize;

  /// User-facing text for the text preview or storage interface: textPreviewRestoreDefault.
  ///
  /// In en, this message translates to:
  /// **'Restore default'**
  String get textPreviewRestoreDefault;

  /// User-facing text for the text preview or storage interface: textPreviewClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get textPreviewClose;

  /// User-facing text for the text preview or storage interface: textPreviewSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Save failed: {error}'**
  String textPreviewSaveFailed(String error);

  /// User-facing text for the text preview or storage interface: textPreviewUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get textPreviewUndo;

  /// User-facing text for the text preview or storage interface: textPreviewRedo.
  ///
  /// In en, this message translates to:
  /// **'Redo'**
  String get textPreviewRedo;

  /// User-facing text for the text preview or storage interface: textPreviewSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get textPreviewSave;

  /// User-facing text for the text preview or storage interface: textPreviewEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get textPreviewEdit;

  /// User-facing text for the text preview or storage interface: textPreviewChartEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit chart'**
  String get textPreviewChartEdit;

  /// User-facing text for the text preview or storage interface: textStorageSkipUnsupportedFormat.
  ///
  /// In en, this message translates to:
  /// **'Skipped unsupported format: {format}'**
  String textStorageSkipUnsupportedFormat(String format);

  /// User-facing text for the text preview or storage interface: textStorageImportSuccess.
  ///
  /// In en, this message translates to:
  /// **'Imported {count, plural, =1{# text file} other{# text files}}'**
  String textStorageImportSuccess(int count);

  /// User-facing text for the text preview or storage interface: textStorageImportFailed.
  ///
  /// In en, this message translates to:
  /// **'Import failed: {error}'**
  String textStorageImportFailed(String error);

  /// User-facing text for the text preview or storage interface: textStorageSaved.
  ///
  /// In en, this message translates to:
  /// **'Text saved'**
  String get textStorageSaved;

  /// User-facing text for the text preview or storage interface: textStorageLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to load text content'**
  String get textStorageLoadFailed;

  /// User-facing text for the text preview or storage interface: textStorageReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to read file data'**
  String get textStorageReadFailed;

  /// User-facing text for the text preview or storage interface: textStorageExportTitle.
  ///
  /// In en, this message translates to:
  /// **'Export text'**
  String get textStorageExportTitle;

  /// User-facing text for the text preview or storage interface: textStorageExportedTo.
  ///
  /// In en, this message translates to:
  /// **'Exported to: {path}'**
  String textStorageExportedTo(String path);

  /// User-facing text for the text preview or storage interface: textStorageExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed: {error}'**
  String textStorageExportFailed(String error);

  /// User-facing text for the text preview or storage interface: textStorageChooseExportDirectory.
  ///
  /// In en, this message translates to:
  /// **'Choose export directory'**
  String get textStorageChooseExportDirectory;

  /// User-facing text for the text preview or storage interface: textStorageFolderExportTitle.
  ///
  /// In en, this message translates to:
  /// **'Export folder'**
  String get textStorageFolderExportTitle;

  /// User-facing text for the text preview or storage interface: textStorageWebFolderExportInfo.
  ///
  /// In en, this message translates to:
  /// **'The browser cannot select an export directory. A ZIP file that preserves the folder structure will be downloaded.'**
  String get textStorageWebFolderExportInfo;

  /// User-facing text for the text preview or storage interface: textStorageCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get textStorageCancel;

  /// User-facing text for the text preview or storage interface: textStorageDownloadZip.
  ///
  /// In en, this message translates to:
  /// **'Download ZIP file'**
  String get textStorageDownloadZip;

  /// User-facing text for the text preview or storage interface: textStorageExportedFiles.
  ///
  /// In en, this message translates to:
  /// **'Exported {count, plural, =1{# file} other{# files}}'**
  String textStorageExportedFiles(int count);

  /// User-facing text for the text preview or storage interface: textStorageExportFolderTitle.
  ///
  /// In en, this message translates to:
  /// **'Export text folder'**
  String get textStorageExportFolderTitle;

  /// User-facing text for the text preview or storage interface: textStorageCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'Copy failed: {error}'**
  String textStorageCopyFailed(String error);

  /// User-facing text for the text preview or storage interface: textStorageCreateNew.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get textStorageCreateNew;

  /// User-facing text for the text preview or storage interface: textStorageImport.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get textStorageImport;

  /// User-facing text for the text preview or storage interface: textStorageTitle.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get textStorageTitle;

  /// User-facing text for the text preview or storage interface: textStorageExportToLocal.
  ///
  /// In en, this message translates to:
  /// **'Export to local'**
  String get textStorageExportToLocal;

  /// User-facing text for the text preview or storage interface: textCreateEnterTitle.
  ///
  /// In en, this message translates to:
  /// **'Please enter a title'**
  String get textCreateEnterTitle;

  /// User-facing text for the text preview or storage interface: textCreateSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Save failed: {error}'**
  String textCreateSaveFailed(String error);

  /// User-facing text for the text preview or storage interface: textCreateNewTitle.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get textCreateNewTitle;

  /// User-facing text for the text preview or storage interface: textCreateSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get textCreateSave;

  /// User-facing text for the text preview or storage interface: textCreateTitleLabel.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get textCreateTitleLabel;

  /// User-facing text for the text preview or storage interface: textCreateTitleHint.
  ///
  /// In en, this message translates to:
  /// **'Enter text title'**
  String get textCreateTitleHint;

  /// User-facing text for the text preview or storage interface: textCreateFormatLabel.
  ///
  /// In en, this message translates to:
  /// **'Format'**
  String get textCreateFormatLabel;

  /// User-facing text for the text preview or storage interface: textCreateContentLabel.
  ///
  /// In en, this message translates to:
  /// **'Text content'**
  String get textCreateContentLabel;

  /// User-facing text for the text preview or storage interface: textCreateContentHint.
  ///
  /// In en, this message translates to:
  /// **'Enter text content...'**
  String get textCreateContentHint;

  /// No description provided for @platformTutorialPlatformSubtitle.
  ///
  /// In en, this message translates to:
  /// **'{platform} background optimization tutorial'**
  String platformTutorialPlatformSubtitle(Object platform);

  /// No description provided for @platformTutorialDetailTitle.
  ///
  /// In en, this message translates to:
  /// **'{platform} background running guide'**
  String platformTutorialDetailTitle(Object platform);

  /// No description provided for @platformTutorialGuideTitle.
  ///
  /// In en, this message translates to:
  /// **'{platform} background optimization guide'**
  String platformTutorialGuideTitle(Object platform);

  /// No description provided for @platformTutorialGuideIntro.
  ///
  /// In en, this message translates to:
  /// **'These steps can help optimize Stroom’s background experience on {platform} devices so tasks can continue running in the background.'**
  String platformTutorialGuideIntro(Object platform);

  /// No description provided for @platformTutorialStepsHeading.
  ///
  /// In en, this message translates to:
  /// **'Optimization steps'**
  String get platformTutorialStepsHeading;

  /// No description provided for @platformTutorialTipsHeading.
  ///
  /// In en, this message translates to:
  /// **'Tip'**
  String get platformTutorialTipsHeading;

  /// No description provided for @platformTutorialTipsDescription.
  ///
  /// In en, this message translates to:
  /// **'After completing these settings, return to the “Background Optimization” page and check that the status has updated. If you still have problems, see another platform’s guide or report the issue on GitHub.'**
  String get platformTutorialTipsDescription;

  /// No description provided for @platformTutorialAndroidStep1Title.
  ///
  /// In en, this message translates to:
  /// **'Turn off battery optimization'**
  String get platformTutorialAndroidStep1Title;

  /// No description provided for @platformTutorialAndroidStep1Description.
  ///
  /// In en, this message translates to:
  /// **'Open Settings → Apps → Stroom → Battery, then choose “Unrestricted” or “Don’t optimize.” You can also tap “Ignore battery optimization” on this app’s “Background Optimization” page to add Stroom to the system power-saving allowlist. Paths vary by device brand.'**
  String get platformTutorialAndroidStep1Description;

  /// No description provided for @platformTutorialAndroidStep2Title.
  ///
  /// In en, this message translates to:
  /// **'Allow background activity'**
  String get platformTutorialAndroidStep2Title;

  /// No description provided for @platformTutorialAndroidStep2Description.
  ///
  /// In en, this message translates to:
  /// **'Open Settings → Apps → Stroom and enable “Allow background activity” and “Allow auto-start.” Some phones also require allowing auto-start in Security Center or Phone Manager.'**
  String get platformTutorialAndroidStep2Description;

  /// No description provided for @platformTutorialAndroidStep3Title.
  ///
  /// In en, this message translates to:
  /// **'Lock the background process'**
  String get platformTutorialAndroidStep3Title;

  /// No description provided for @platformTutorialAndroidStep3Description.
  ///
  /// In en, this message translates to:
  /// **'In the recent-apps view, swipe down on the Stroom card or tap its lock icon to prevent the system from clearing the app.'**
  String get platformTutorialAndroidStep3Description;

  /// No description provided for @platformTutorialAndroidStep4Title.
  ///
  /// In en, this message translates to:
  /// **'Allow notifications (Android 13+)'**
  String get platformTutorialAndroidStep4Title;

  /// No description provided for @platformTutorialAndroidStep4Description.
  ///
  /// In en, this message translates to:
  /// **'Android 13 and later require notification permission. Without it, the foreground notification for the background service is hidden, though the service still runs. The app requests permission when you first tap “Start service,” or you can enable it in Settings → Apps → Stroom → Notifications.'**
  String get platformTutorialAndroidStep4Description;

  /// No description provided for @platformTutorialAndroidStep5Title.
  ///
  /// In en, this message translates to:
  /// **'Ignore battery optimization'**
  String get platformTutorialAndroidStep5Title;

  /// No description provided for @platformTutorialAndroidStep5Description.
  ///
  /// In en, this message translates to:
  /// **'When you enable “Task completion notifications” in Stroom, the app requests the related permission. You can also check that Stroom is set to “Don’t optimize” in Settings → Apps → Special app access → Battery optimization.'**
  String get platformTutorialAndroidStep5Description;

  /// No description provided for @platformTutorialAndroidStep6Title.
  ///
  /// In en, this message translates to:
  /// **'Auto-start and background management on Android devices'**
  String get platformTutorialAndroidStep6Title;

  /// No description provided for @platformTutorialAndroidStep6Description.
  ///
  /// In en, this message translates to:
  /// **'Device manufacturers often add their own background controls:\n• Xiaomi/Redmi (MIUI/HyperOS): Settings → Apps → Permissions → Autostart; allow Stroom. Then open Battery → App battery saver → Stroom → No restrictions.\n• Huawei/Honor (EMUI/HarmonyOS): Settings → Apps → App launch → Stroom → Manage manually; allow auto-launch, secondary launch, and background activity.\n• OPPO/OnePlus/realme (ColorOS): Settings → Battery → App battery management → Stroom; allow full background activity.\n• vivo/iQOO (OriginOS): iManager → App management → Autostart; allow Stroom.'**
  String get platformTutorialAndroidStep6Description;

  /// No description provided for @platformTutorialAndroidStep7Title.
  ///
  /// In en, this message translates to:
  /// **'Turn off lock-screen cleanup and power-saving modes'**
  String get platformTutorialAndroidStep7Title;

  /// No description provided for @platformTutorialAndroidStep7Description.
  ///
  /// In en, this message translates to:
  /// **'Open Settings → Battery and turn off “Power saving” or “Ultra power saving.” Also set “Clear memory after locking” to “Don’t clear.” Power-saving modes restrict background activity and may affect task completion.'**
  String get platformTutorialAndroidStep7Description;

  /// No description provided for @platformTutorialIosStep1Title.
  ///
  /// In en, this message translates to:
  /// **'Enable Background App Refresh'**
  String get platformTutorialIosStep1Title;

  /// No description provided for @platformTutorialIosStep1Description.
  ///
  /// In en, this message translates to:
  /// **'Open Settings → General → Background App Refresh, find Stroom, and turn it on. Choose “Wi-Fi & Cellular Data” for the best experience.'**
  String get platformTutorialIosStep1Description;

  /// No description provided for @platformTutorialIosStep2Title.
  ///
  /// In en, this message translates to:
  /// **'Allow notifications'**
  String get platformTutorialIosStep2Title;

  /// No description provided for @platformTutorialIosStep2Description.
  ///
  /// In en, this message translates to:
  /// **'Open Settings → Notifications → Stroom and turn on “Allow Notifications.” Enable both banners and Notification Center so you can see task updates promptly.'**
  String get platformTutorialIosStep2Description;

  /// No description provided for @platformTutorialIosStep3Title.
  ///
  /// In en, this message translates to:
  /// **'Turn off Low Power Mode'**
  String get platformTutorialIosStep3Title;

  /// No description provided for @platformTutorialIosStep3Description.
  ///
  /// In en, this message translates to:
  /// **'Open Settings → Battery and turn off “Low Power Mode.” The system restricts background activity while this mode is on.'**
  String get platformTutorialIosStep3Description;

  /// No description provided for @platformTutorialIosStep4Title.
  ///
  /// In en, this message translates to:
  /// **'Understand iOS background limits'**
  String get platformTutorialIosStep4Title;

  /// No description provided for @platformTutorialIosStep4Description.
  ///
  /// In en, this message translates to:
  /// **'Versions before iOS 26 do not allow apps to stay in the background like Android apps. The system gives apps brief execution time only at certain times, such as Background App Refresh, location updates, or audio playback, and may suspend long-running tasks. We recommend:\n• Keep Stroom in the foreground for long-running tasks.\n• Return to the app periodically to refresh its background time.\n• Turn on “Task completion notifications” for important tasks.'**
  String get platformTutorialIosStep4Description;

  /// No description provided for @platformTutorialIosStep5Title.
  ///
  /// In en, this message translates to:
  /// **'Background tips while tasks run'**
  String get platformTutorialIosStep5Title;

  /// No description provided for @platformTutorialIosStep5Description.
  ///
  /// In en, this message translates to:
  /// **'iOS 26 and later support persistent background tasks. Tasks usually continue if you switch apps or lock the screen, though the system may stop them when resources are scarce; progress appears on the Lock Screen.\n\nEarlier iOS versions do not support persistent background tasks. Return to the app every few minutes (5–10 minutes is a guideline; the system decides) to refresh background time and prevent suspension.\n\nOn every version, do not swipe Stroom away in the app switcher; doing so immediately stops all running tasks.'**
  String get platformTutorialIosStep5Description;

  /// No description provided for @platformTutorialIosStep6Title.
  ///
  /// In en, this message translates to:
  /// **'Keep the app in the foreground'**
  String get platformTutorialIosStep6Title;

  /// No description provided for @platformTutorialIosStep6Description.
  ///
  /// In en, this message translates to:
  /// **'On versions earlier than iOS 26, apps have limited background time. For long-running tasks, keep Stroom in the foreground or return to it periodically to extend that time.'**
  String get platformTutorialIosStep6Description;

  /// No description provided for @platformTutorialWindowsStep1Title.
  ///
  /// In en, this message translates to:
  /// **'Minimize when closing the window'**
  String get platformTutorialWindowsStep1Title;

  /// No description provided for @platformTutorialWindowsStep1Description.
  ///
  /// In en, this message translates to:
  /// **'By default, clicking the window’s close button minimizes Stroom to the system tray (near the clock) so it can keep running. Restore it from the tray icon or “Show main window” menu. Do not quit while tasks are running. To exit, use “Exit application completely” on the “Background Optimization” page or choose “Quit Stroom” from the tray menu.'**
  String get platformTutorialWindowsStep1Description;

  /// No description provided for @platformTutorialWindowsStep2Title.
  ///
  /// In en, this message translates to:
  /// **'Turn off Battery Saver'**
  String get platformTutorialWindowsStep2Title;

  /// No description provided for @platformTutorialWindowsStep2Description.
  ///
  /// In en, this message translates to:
  /// **'Open Settings → System → Power & sleep and turn off Battery Saver. Alternatively, configure it to turn on only when the battery falls below a chosen level.'**
  String get platformTutorialWindowsStep2Description;

  /// No description provided for @platformTutorialWindowsStep3Title.
  ///
  /// In en, this message translates to:
  /// **'Allow background apps'**
  String get platformTutorialWindowsStep3Title;

  /// No description provided for @platformTutorialWindowsStep3Description.
  ///
  /// In en, this message translates to:
  /// **'Open Settings → Privacy & security → Background apps, find Stroom, and make sure it is enabled. On Windows 11, go to Settings → Apps → Installed apps → Stroom → Advanced options → Background app permissions and choose “Always.”'**
  String get platformTutorialWindowsStep3Description;

  /// No description provided for @platformTutorialWindowsStep4Title.
  ///
  /// In en, this message translates to:
  /// **'Turn off sleep mode (optional)'**
  String get platformTutorialWindowsStep4Title;

  /// No description provided for @platformTutorialWindowsStep4Description.
  ///
  /// In en, this message translates to:
  /// **'To keep Stroom running for long periods, open Settings → System → Power and set “Sleep” to “Never” (when plugged in only).'**
  String get platformTutorialWindowsStep4Description;

  /// No description provided for @platformTutorialWindowsStep5Title.
  ///
  /// In en, this message translates to:
  /// **'Add Stroom to startup'**
  String get platformTutorialWindowsStep5Title;

  /// No description provided for @platformTutorialWindowsStep5Description.
  ///
  /// In en, this message translates to:
  /// **'Open Task Manager (Ctrl+Shift+Esc) → Startup, find Stroom, and right-click “Enable.” Or open Settings → Apps → Startup and turn on Stroom.'**
  String get platformTutorialWindowsStep5Description;

  /// No description provided for @platformTutorialMacosStep1Title.
  ///
  /// In en, this message translates to:
  /// **'Minimize when closing the window'**
  String get platformTutorialMacosStep1Title;

  /// No description provided for @platformTutorialMacosStep1Description.
  ///
  /// In en, this message translates to:
  /// **'By default, closing the window keeps Stroom running in the menu bar (top-right of the screen). Click its menu bar icon or choose “Show main window” to restore it. Do not quit while tasks are running. To exit, use “Exit application completely” on the “Background Optimization” page or choose “Quit Stroom” from the menu bar menu.'**
  String get platformTutorialMacosStep1Description;

  /// No description provided for @platformTutorialMacosStep2Title.
  ///
  /// In en, this message translates to:
  /// **'Allow notifications'**
  String get platformTutorialMacosStep2Title;

  /// No description provided for @platformTutorialMacosStep2Description.
  ///
  /// In en, this message translates to:
  /// **'Open System Settings → Notifications → Stroom and turn on “Allow Notifications.” We recommend enabling both banners and Notification Center.'**
  String get platformTutorialMacosStep2Description;

  /// No description provided for @platformTutorialMacosStep3Title.
  ///
  /// In en, this message translates to:
  /// **'Turn off Low Power Mode (MacBook)'**
  String get platformTutorialMacosStep3Title;

  /// No description provided for @platformTutorialMacosStep3Description.
  ///
  /// In en, this message translates to:
  /// **'Open System Settings → Battery → Power Adapter and turn off “Low Power Mode.” This mode restricts background activity.'**
  String get platformTutorialMacosStep3Description;

  /// No description provided for @platformTutorialMacosStep4Title.
  ///
  /// In en, this message translates to:
  /// **'Keep the app active'**
  String get platformTutorialMacosStep4Title;

  /// No description provided for @platformTutorialMacosStep4Description.
  ///
  /// In en, this message translates to:
  /// **'macOS places few restrictions on background apps. For long-running tasks, leave the Stroom window open. Avoid force-quitting the app; closing the window is enough.'**
  String get platformTutorialMacosStep4Description;

  /// No description provided for @platformTutorialMacosStep5Title.
  ///
  /// In en, this message translates to:
  /// **'Launch at login (optional)'**
  String get platformTutorialMacosStep5Title;

  /// No description provided for @platformTutorialMacosStep5Description.
  ///
  /// In en, this message translates to:
  /// **'Open System Settings → General → Login Items and add Stroom so it starts automatically when your computer starts.'**
  String get platformTutorialMacosStep5Description;

  /// No description provided for @platformTutorialLinuxStep1Title.
  ///
  /// In en, this message translates to:
  /// **'Minimize when closing the window'**
  String get platformTutorialLinuxStep1Title;

  /// No description provided for @platformTutorialLinuxStep1Description.
  ///
  /// In en, this message translates to:
  /// **'By default, closing the window hides Stroom in the system tray (requires a desktop environment with StatusNotifierItem support and libayatana-appindicator3-dev at build time). Restore it from the tray menu using “Show main window.” Do not quit while tasks are running. To exit, use “Exit application completely” on the “Background Optimization” page or choose “Quit Stroom” from the tray menu.'**
  String get platformTutorialLinuxStep1Description;

  /// No description provided for @platformTutorialLinuxStep2Title.
  ///
  /// In en, this message translates to:
  /// **'Desktop environment settings'**
  String get platformTutorialLinuxStep2Title;

  /// No description provided for @platformTutorialLinuxStep2Description.
  ///
  /// In en, this message translates to:
  /// **'Depending on your desktop environment (GNOME, KDE, XFCE, etc.), open System Settings → Apps, find Stroom, and make sure background activity is not restricted.'**
  String get platformTutorialLinuxStep2Description;

  /// No description provided for @platformTutorialLinuxStep3Title.
  ///
  /// In en, this message translates to:
  /// **'Use a systemd service (optional)'**
  String get platformTutorialLinuxStep3Title;

  /// No description provided for @platformTutorialLinuxStep3Description.
  ///
  /// In en, this message translates to:
  /// **'For long-running background work, create a systemd user service. Create a stroom.service file under ~/.config/systemd/user/ and set ExecStart to the Stroom executable.'**
  String get platformTutorialLinuxStep3Description;

  /// No description provided for @platformTutorialLinuxStep4Title.
  ///
  /// In en, this message translates to:
  /// **'Disable sleep'**
  String get platformTutorialLinuxStep4Title;

  /// No description provided for @platformTutorialLinuxStep4Description.
  ///
  /// In en, this message translates to:
  /// **'For a server or desktop that needs to run for a long time, set HandleLidSwitch=ignore in /etc/systemd/logind.conf to prevent sleep when the lid closes.'**
  String get platformTutorialLinuxStep4Description;

  /// No description provided for @platformTutorialLinuxStep5Title.
  ///
  /// In en, this message translates to:
  /// **'Enable autostart'**
  String get platformTutorialLinuxStep5Title;

  /// No description provided for @platformTutorialLinuxStep5Description.
  ///
  /// In en, this message translates to:
  /// **'In GNOME, use Tweaks → Startup Applications → Add Stroom. Or create a stroom.desktop file under ~/.config/autostart/.'**
  String get platformTutorialLinuxStep5Description;

  /// No description provided for @platformTutorialWebStep1Title.
  ///
  /// In en, this message translates to:
  /// **'Keep the tab open'**
  String get platformTutorialWebStep1Title;

  /// No description provided for @platformTutorialWebStep1Description.
  ///
  /// In en, this message translates to:
  /// **'Web browsers do not support background services. Keep the Stroom tab open while tasks run; closing the tab or refreshing the page immediately interrupts them.'**
  String get platformTutorialWebStep1Description;

  /// No description provided for @platformTutorialWebStep2Title.
  ///
  /// In en, this message translates to:
  /// **'Prevent the browser from suspending the tab'**
  String get platformTutorialWebStep2Title;

  /// No description provided for @platformTutorialWebStep2Description.
  ///
  /// In en, this message translates to:
  /// **'Browsers may freeze inactive background tabs to save resources. Keep the Stroom tab in the foreground while tasks run, or interact with the page periodically to keep it active.'**
  String get platformTutorialWebStep2Description;

  /// No description provided for @browserNavigationFailed.
  ///
  /// In en, this message translates to:
  /// **'Page navigation failed; address restored'**
  String get browserNavigationFailed;

  /// No description provided for @browserAddressHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a web address'**
  String get browserAddressHint;

  /// No description provided for @browserUserScripts.
  ///
  /// In en, this message translates to:
  /// **'User scripts'**
  String get browserUserScripts;

  /// No description provided for @browserSwitchToMobile.
  ///
  /// In en, this message translates to:
  /// **'Switch to mobile view'**
  String get browserSwitchToMobile;

  /// No description provided for @browserSwitchToDesktop.
  ///
  /// In en, this message translates to:
  /// **'Switch to desktop view'**
  String get browserSwitchToDesktop;

  /// No description provided for @browserUaSwitchedDesktop.
  ///
  /// In en, this message translates to:
  /// **'Switched to desktop user agent'**
  String get browserUaSwitchedDesktop;

  /// No description provided for @browserUaSwitchedMobile.
  ///
  /// In en, this message translates to:
  /// **'Switched to mobile user agent'**
  String get browserUaSwitchedMobile;

  /// No description provided for @browserCookieRetentionOnTooltip.
  ///
  /// In en, this message translates to:
  /// **'Cookie persistence (on)'**
  String get browserCookieRetentionOnTooltip;

  /// No description provided for @browserCookieRetentionOffTooltip.
  ///
  /// In en, this message translates to:
  /// **'Cookie persistence (off)'**
  String get browserCookieRetentionOffTooltip;

  /// No description provided for @browserCookiePersistenceEnabled.
  ///
  /// In en, this message translates to:
  /// **'Cookie persistence enabled'**
  String get browserCookiePersistenceEnabled;

  /// No description provided for @browserCookiePersistenceDisabled.
  ///
  /// In en, this message translates to:
  /// **'Cookie persistence disabled'**
  String get browserCookiePersistenceDisabled;

  /// No description provided for @browserSniffPanelHideTooltip.
  ///
  /// In en, this message translates to:
  /// **'Hide sniff panel'**
  String get browserSniffPanelHideTooltip;

  /// No description provided for @browserSniffPanelShowTooltip.
  ///
  /// In en, this message translates to:
  /// **'Show sniff panel'**
  String get browserSniffPanelShowTooltip;

  /// No description provided for @browserAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get browserAdd;

  /// No description provided for @browserNoScripts.
  ///
  /// In en, this message translates to:
  /// **'No scripts yet. Tap “Add” to create one.'**
  String get browserNoScripts;

  /// No description provided for @browserUnnamedScript.
  ///
  /// In en, this message translates to:
  /// **'Untitled script'**
  String get browserUnnamedScript;

  /// No description provided for @browserScriptMatchCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} matching rule} other{{count} matching rules}}'**
  String browserScriptMatchCount(num count);

  /// No description provided for @browserScriptOriginManual.
  ///
  /// In en, this message translates to:
  /// **'Added manually'**
  String get browserScriptOriginManual;

  /// No description provided for @browserScriptVersion.
  ///
  /// In en, this message translates to:
  /// **'@version {version}'**
  String browserScriptVersion(Object version);

  /// No description provided for @browserScriptEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get browserScriptEnabled;

  /// No description provided for @browserScriptDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get browserScriptDisabled;

  /// No description provided for @browserScriptRuntimeError.
  ///
  /// In en, this message translates to:
  /// **'This script encountered a runtime error. Check its code and page compatibility.'**
  String get browserScriptRuntimeError;

  /// No description provided for @browserScriptDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get browserScriptDelete;

  /// No description provided for @browserDeleteScriptTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete script?'**
  String get browserDeleteScriptTitle;

  /// No description provided for @browserDeleteScriptConfirmation.
  ///
  /// In en, this message translates to:
  /// **'This script will be removed from this browser. This action cannot be undone.'**
  String get browserDeleteScriptConfirmation;

  /// No description provided for @browserEditScript.
  ///
  /// In en, this message translates to:
  /// **'Edit script'**
  String get browserEditScript;

  /// No description provided for @browserScriptName.
  ///
  /// In en, this message translates to:
  /// **'Script name'**
  String get browserScriptName;

  /// No description provided for @browserScriptCode.
  ///
  /// In en, this message translates to:
  /// **'Script code (JavaScript)'**
  String get browserScriptCode;

  /// No description provided for @browserAddScriptMethod.
  ///
  /// In en, this message translates to:
  /// **'Choose how to add a script'**
  String get browserAddScriptMethod;

  /// No description provided for @browserImportFromUrl.
  ///
  /// In en, this message translates to:
  /// **'Import from URL'**
  String get browserImportFromUrl;

  /// No description provided for @browserEnterManually.
  ///
  /// In en, this message translates to:
  /// **'Enter manually'**
  String get browserEnterManually;

  /// No description provided for @browserScriptTrustWarningTitle.
  ///
  /// In en, this message translates to:
  /// **'Only import scripts you trust'**
  String get browserScriptTrustWarningTitle;

  /// No description provided for @browserScriptTrustWarning.
  ///
  /// In en, this message translates to:
  /// **'Only add scripts you trust, or they may leak data. Scripts can read or modify webpage content.'**
  String get browserScriptTrustWarning;

  /// No description provided for @browserContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get browserContinue;

  /// No description provided for @browserManualUserscriptLabel.
  ///
  /// In en, this message translates to:
  /// **'Tampermonkey userscript'**
  String get browserManualUserscriptLabel;

  /// No description provided for @browserScriptImportUrl.
  ///
  /// In en, this message translates to:
  /// **'Script URL'**
  String get browserScriptImportUrl;

  /// No description provided for @browserScriptImportFetch.
  ///
  /// In en, this message translates to:
  /// **'Fetch preview'**
  String get browserScriptImportFetch;

  /// No description provided for @browserScriptPreview.
  ///
  /// In en, this message translates to:
  /// **'Script source preview'**
  String get browserScriptPreview;

  /// No description provided for @browserScriptImportInvalidUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid HTTPS URL.'**
  String get browserScriptImportInvalidUrl;

  /// No description provided for @browserScriptImportUnsupportedUrl.
  ///
  /// In en, this message translates to:
  /// **'Use a Greasy Fork .user.js URL or a GitHub Raw URL.'**
  String get browserScriptImportUnsupportedUrl;

  /// No description provided for @browserScriptImportRedirectedUrl.
  ///
  /// In en, this message translates to:
  /// **'The URL redirected to an unsupported or insecure address.'**
  String get browserScriptImportRedirectedUrl;

  /// No description provided for @browserScriptImportNotScript.
  ///
  /// In en, this message translates to:
  /// **'The response is empty or does not appear to be a JavaScript script.'**
  String get browserScriptImportNotScript;

  /// No description provided for @browserScriptImportNetworkError.
  ///
  /// In en, this message translates to:
  /// **'Could not fetch the script. Check the URL and your connection.'**
  String get browserScriptImportNetworkError;

  /// No description provided for @browserScriptImportHttpError.
  ///
  /// In en, this message translates to:
  /// **'The server returned HTTP {status}.'**
  String browserScriptImportHttpError(Object status);

  /// No description provided for @browserCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get browserCancel;

  /// No description provided for @browserSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get browserSave;

  /// No description provided for @browserCookiesConfirmClear.
  ///
  /// In en, this message translates to:
  /// **'Confirm clearing'**
  String get browserCookiesConfirmClear;

  /// No description provided for @browserCookiesConfirmClearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear all cookies?\nThis action cannot be undone.'**
  String get browserCookiesConfirmClearAll;

  /// No description provided for @browserCookiesClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get browserCookiesClear;

  /// No description provided for @browserCookiesCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get browserCookiesCancel;

  /// No description provided for @browserCookiesClearedAll.
  ///
  /// In en, this message translates to:
  /// **'All cookies cleared'**
  String get browserCookiesClearedAll;

  /// No description provided for @browserCookiesClearFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not clear. Try again.'**
  String get browserCookiesClearFailed;

  /// No description provided for @browserCookiesClearedDomain.
  ///
  /// In en, this message translates to:
  /// **'All cookies for {domain} cleared'**
  String browserCookiesClearedDomain(Object domain);

  /// No description provided for @browserCookiesClearDomainConfirm.
  ///
  /// In en, this message translates to:
  /// **'Clear all cookies for {domain}?'**
  String browserCookiesClearDomainConfirm(Object domain);

  /// No description provided for @browserCookiesPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Browser data management'**
  String get browserCookiesPageTitle;

  /// No description provided for @browserCookiesRetentionTitle.
  ///
  /// In en, this message translates to:
  /// **'Keep cookies when exiting'**
  String get browserCookiesRetentionTitle;

  /// No description provided for @browserCookiesRetentionOn.
  ///
  /// In en, this message translates to:
  /// **'Enabled — cookies are kept when exiting'**
  String get browserCookiesRetentionOn;

  /// No description provided for @browserCookiesRetentionOff.
  ///
  /// In en, this message translates to:
  /// **'Disabled — cookies are cleared when exiting'**
  String get browserCookiesRetentionOff;

  /// No description provided for @browserCookiesClearAllTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear all cookies'**
  String get browserCookiesClearAllTitle;

  /// No description provided for @browserCookiesClearAllDescription.
  ///
  /// In en, this message translates to:
  /// **'Delete all saved website cookies'**
  String get browserCookiesClearAllDescription;

  /// No description provided for @browserCookiesEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No persistent data'**
  String get browserCookiesEmptyTitle;

  /// No description provided for @browserCookiesEmptyDescription.
  ///
  /// In en, this message translates to:
  /// **'Use the built-in browser and enable cookie persistence to see saved data here.'**
  String get browserCookiesEmptyDescription;

  /// No description provided for @browserCookiesStoredCount.
  ///
  /// In en, this message translates to:
  /// **'Stored cookies ({count})'**
  String browserCookiesStoredCount(Object count);

  /// No description provided for @browserCookiesDomainCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} cookie} other{{count} cookies}}'**
  String browserCookiesDomainCount(num count);

  /// No description provided for @browserCookiesClearDomainTooltip.
  ///
  /// In en, this message translates to:
  /// **'Clear all cookies for this domain'**
  String get browserCookiesClearDomainTooltip;

  /// No description provided for @browserCookiesDeleteOneTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete this cookie'**
  String get browserCookiesDeleteOneTooltip;

  /// No description provided for @browserCookiesDeletedOne.
  ///
  /// In en, this message translates to:
  /// **'Cookie deleted'**
  String get browserCookiesDeletedOne;

  /// No description provided for @browserCookiesDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not delete. Try again.'**
  String get browserCookiesDeleteFailed;

  /// No description provided for @browserCookiesEmptyValue.
  ///
  /// In en, this message translates to:
  /// **'(empty value)'**
  String get browserCookiesEmptyValue;

  /// No description provided for @platformTutorialPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Platform tutorials'**
  String get platformTutorialPageTitle;

  /// No description provided for @browserRecoveryOpenPage.
  ///
  /// In en, this message translates to:
  /// **'Open recovery page'**
  String get browserRecoveryOpenPage;

  /// Media gallery and image editor interface copy.
  ///
  /// In en, this message translates to:
  /// **'Preview is not supported for .{format} files'**
  String galleryUnsupportedPreview(String format);

  /// No description provided for @errorOperationFailed.
  ///
  /// In en, this message translates to:
  /// **'The operation could not be completed.'**
  String get errorOperationFailed;

  /// No description provided for @errorOperationFailedTryAgain.
  ///
  /// In en, this message translates to:
  /// **'The operation could not be completed. Please try again.'**
  String get errorOperationFailedTryAgain;

  /// Media gallery and image editor interface copy.
  ///
  /// In en, this message translates to:
  /// **'Could not take a photo: {error}'**
  String galleryCameraFailed(String error);

  /// No description provided for @galleryPhotoSaved.
  ///
  /// In en, this message translates to:
  /// **'Photo saved'**
  String get galleryPhotoSaved;

  /// Media gallery and image editor interface copy.
  ///
  /// In en, this message translates to:
  /// **'Skipped unsupported format: {format}'**
  String galleryUnsupportedImportFormat(String format);

  /// Media gallery and image editor interface copy.
  ///
  /// In en, this message translates to:
  /// **'Imported {count, plural, =1{# image} other{# images}}'**
  String galleryImportImagesCount(int count);

  /// Media gallery and image editor interface copy.
  ///
  /// In en, this message translates to:
  /// **'Imported {count, plural, =1{# video} other{# videos}}'**
  String galleryImportVideosCount(int count);

  /// Media gallery and image editor interface copy.
  ///
  /// In en, this message translates to:
  /// **'Import failed: {error}'**
  String galleryImportFailed(String error);

  /// No description provided for @galleryFileReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read file data'**
  String get galleryFileReadFailed;

  /// No description provided for @galleryExportImageTitle.
  ///
  /// In en, this message translates to:
  /// **'Export image'**
  String get galleryExportImageTitle;

  /// No description provided for @galleryExportVideoTitle.
  ///
  /// In en, this message translates to:
  /// **'Export video'**
  String get galleryExportVideoTitle;

  /// Media gallery and image editor interface copy.
  ///
  /// In en, this message translates to:
  /// **'Exported to: {path}'**
  String galleryExportedTo(String path);

  /// Media gallery and image editor interface copy.
  ///
  /// In en, this message translates to:
  /// **'Export failed: {error}'**
  String galleryExportFailed(String error);

  /// No description provided for @galleryChooseExportDirectory.
  ///
  /// In en, this message translates to:
  /// **'Choose export directory'**
  String get galleryChooseExportDirectory;

  /// Media gallery and image editor interface copy.
  ///
  /// In en, this message translates to:
  /// **'Exported {count, plural, =1{# file} other{# files}}'**
  String galleryExportedFilesCount(int count);

  /// No description provided for @galleryFolderExportTitle.
  ///
  /// In en, this message translates to:
  /// **'Export folder'**
  String get galleryFolderExportTitle;

  /// No description provided for @galleryWebFolderExportInfo.
  ///
  /// In en, this message translates to:
  /// **'The browser cannot select an export directory. A ZIP file that preserves the folder structure will be downloaded.'**
  String get galleryWebFolderExportInfo;

  /// No description provided for @galleryDownloadZip.
  ///
  /// In en, this message translates to:
  /// **'Download ZIP file'**
  String get galleryDownloadZip;

  /// No description provided for @galleryExportImageFolderTitle.
  ///
  /// In en, this message translates to:
  /// **'Export image folder'**
  String get galleryExportImageFolderTitle;

  /// No description provided for @galleryExportVideoFolderTitle.
  ///
  /// In en, this message translates to:
  /// **'Export video folder'**
  String get galleryExportVideoFolderTitle;

  /// No description provided for @galleryImagePageTitle.
  ///
  /// In en, this message translates to:
  /// **'Gallery'**
  String get galleryImagePageTitle;

  /// No description provided for @galleryVideoPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Videos'**
  String get galleryVideoPageTitle;

  /// No description provided for @galleryTakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get galleryTakePhoto;

  /// No description provided for @galleryRecordVideo.
  ///
  /// In en, this message translates to:
  /// **'Record'**
  String get galleryRecordVideo;

  /// No description provided for @galleryImport.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get galleryImport;

  /// No description provided for @galleryExportToLocal.
  ///
  /// In en, this message translates to:
  /// **'Export to local'**
  String get galleryExportToLocal;

  /// No description provided for @galleryPlayVideo.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get galleryPlayVideo;

  /// Media gallery and image editor interface copy.
  ///
  /// In en, this message translates to:
  /// **'Copy failed: {error}'**
  String galleryCopyFailed(String error);

  /// No description provided for @galleryVideoSaved.
  ///
  /// In en, this message translates to:
  /// **'Video saved'**
  String get galleryVideoSaved;

  /// Media gallery and image editor interface copy.
  ///
  /// In en, this message translates to:
  /// **'Recording failed: {error}'**
  String galleryVideoRecordFailed(String error);

  /// No description provided for @galleryVideoLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load video'**
  String get galleryVideoLoadFailed;

  /// No description provided for @imageEditorSaveImageTitle.
  ///
  /// In en, this message translates to:
  /// **'Save image'**
  String get imageEditorSaveImageTitle;

  /// No description provided for @imageEditorSaveImagePrompt.
  ///
  /// In en, this message translates to:
  /// **'Choose how to save the image:'**
  String get imageEditorSaveImagePrompt;

  /// No description provided for @imageEditorOverwrite.
  ///
  /// In en, this message translates to:
  /// **'Overwrite'**
  String get imageEditorOverwrite;

  /// No description provided for @imageEditorSaveAs.
  ///
  /// In en, this message translates to:
  /// **'Save as'**
  String get imageEditorSaveAs;

  /// No description provided for @imageEditorSavePhotoTitle.
  ///
  /// In en, this message translates to:
  /// **'Save photo'**
  String get imageEditorSavePhotoTitle;

  /// No description provided for @imageEditorSavePhotoPrompt.
  ///
  /// In en, this message translates to:
  /// **'Save this photo?'**
  String get imageEditorSavePhotoPrompt;

  /// No description provided for @imageEditorDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get imageEditorDiscard;

  /// No description provided for @imageEditorDoneLoading.
  ///
  /// In en, this message translates to:
  /// **'Generating image. Please wait…'**
  String get imageEditorDoneLoading;

  /// Media gallery and image editor interface copy.
  ///
  /// In en, this message translates to:
  /// **'Quick edit – {fileName}'**
  String imageEditorQuickTitle(String fileName);

  /// No description provided for @imageEditorNotReady.
  ///
  /// In en, this message translates to:
  /// **'The editor is not ready. Please try again in a moment.'**
  String get imageEditorNotReady;

  /// Media gallery and image editor interface copy.
  ///
  /// In en, this message translates to:
  /// **'Could not process image: {error}'**
  String imageEditorProcessingFailed(String error);

  /// No description provided for @imageEditorLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load image'**
  String get imageEditorLoadFailed;

  /// No description provided for @imageEditorProcessing.
  ///
  /// In en, this message translates to:
  /// **'Processing image. Please wait…'**
  String get imageEditorProcessing;

  /// No description provided for @imageEditorRotateLeft.
  ///
  /// In en, this message translates to:
  /// **'Rotate left'**
  String get imageEditorRotateLeft;

  /// No description provided for @imageEditorRotateRight.
  ///
  /// In en, this message translates to:
  /// **'Rotate right'**
  String get imageEditorRotateRight;

  /// No description provided for @imageEditorFlip.
  ///
  /// In en, this message translates to:
  /// **'Flip'**
  String get imageEditorFlip;

  /// No description provided for @imageEditorCrop.
  ///
  /// In en, this message translates to:
  /// **'Crop'**
  String get imageEditorCrop;

  /// No description provided for @imageViewerImageSavedAsCopy.
  ///
  /// In en, this message translates to:
  /// **'Image saved as a copy'**
  String get imageViewerImageSavedAsCopy;

  /// No description provided for @imageViewerImageUpdated.
  ///
  /// In en, this message translates to:
  /// **'Image updated'**
  String get imageViewerImageUpdated;

  /// Media gallery and image editor interface copy.
  ///
  /// In en, this message translates to:
  /// **'Could not save image: {error}'**
  String imageViewerSaveFailed(String error);

  /// No description provided for @imageViewerInvalidIndex.
  ///
  /// In en, this message translates to:
  /// **'Invalid image index'**
  String get imageViewerInvalidIndex;

  /// Suggested archive filename shown when exporting gallery media.
  ///
  /// In en, this message translates to:
  /// **'image-export.zip'**
  String get galleryExportImageArchiveFileName;

  /// Suggested archive filename shown when exporting gallery media.
  ///
  /// In en, this message translates to:
  /// **'video-export.zip'**
  String get galleryExportVideoArchiveFileName;

  /// Suggested archive filename shown when exporting a gallery folder.
  ///
  /// In en, this message translates to:
  /// **'image-folder-export.zip'**
  String get galleryExportImageFolderArchiveFileName;

  /// Suggested archive filename shown when exporting a gallery folder.
  ///
  /// In en, this message translates to:
  /// **'video-folder-export.zip'**
  String get galleryExportVideoFolderArchiveFileName;

  /// No description provided for @catCatchPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Web Resource Downloader'**
  String get catCatchPageTitle;

  /// No description provided for @catCatchAddTask.
  ///
  /// In en, this message translates to:
  /// **'Add task'**
  String get catCatchAddTask;

  /// No description provided for @catCatchOpenBrowser.
  ///
  /// In en, this message translates to:
  /// **'Built-in browser'**
  String get catCatchOpenBrowser;

  /// No description provided for @catCatchEmptyState.
  ///
  /// In en, this message translates to:
  /// **'No download tasks yet'**
  String get catCatchEmptyState;

  /// No description provided for @catCatchEmptyStateHint.
  ///
  /// In en, this message translates to:
  /// **'Tap + in the top right to add a download task'**
  String get catCatchEmptyStateHint;

  /// No description provided for @catCatchInvalidCapturedUrl.
  ///
  /// In en, this message translates to:
  /// **'The captured URL is invalid'**
  String get catCatchInvalidCapturedUrl;

  /// No description provided for @catCatchCapturedFromBrowser.
  ///
  /// In en, this message translates to:
  /// **'Captured from browser: {url}'**
  String catCatchCapturedFromBrowser(String url);

  /// No description provided for @catCatchEnterValidUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter at least one valid URL'**
  String get catCatchEnterValidUrl;

  /// No description provided for @catCatchTaskAdded.
  ///
  /// In en, this message translates to:
  /// **'Task added'**
  String get catCatchTaskAdded;

  /// No description provided for @catCatchTasksAdded.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} task added} other{{count} tasks added}}'**
  String catCatchTasksAdded(int count);

  /// No description provided for @catCatchViewTaskList.
  ///
  /// In en, this message translates to:
  /// **'View task list'**
  String get catCatchViewTaskList;

  /// No description provided for @catCatchUrlHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a video/audio webpage URL'**
  String get catCatchUrlHint;

  /// No description provided for @catCatchDeleteTask.
  ///
  /// In en, this message translates to:
  /// **'Delete this task'**
  String get catCatchDeleteTask;

  /// No description provided for @catCatchHour.
  ///
  /// In en, this message translates to:
  /// **'Hours'**
  String get catCatchHour;

  /// No description provided for @catCatchMinute.
  ///
  /// In en, this message translates to:
  /// **'Minutes'**
  String get catCatchMinute;

  /// No description provided for @catCatchSecond.
  ///
  /// In en, this message translates to:
  /// **'Seconds'**
  String get catCatchSecond;

  /// No description provided for @catCatchDurationPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview: '**
  String get catCatchDurationPreview;

  /// No description provided for @catCatchDurationFormat.
  ///
  /// In en, this message translates to:
  /// **'hr:min:sec'**
  String get catCatchDurationFormat;

  /// No description provided for @catCatchDurationFilterHint.
  ///
  /// In en, this message translates to:
  /// **'Optional: filter video resources by duration. Leave blank to show all resources for selection'**
  String get catCatchDurationFilterHint;

  /// No description provided for @catCatchVideoSaveTo.
  ///
  /// In en, this message translates to:
  /// **'Save video to'**
  String get catCatchVideoSaveTo;

  /// No description provided for @catCatchAudioSaveTo.
  ///
  /// In en, this message translates to:
  /// **'Save audio to'**
  String get catCatchAudioSaveTo;

  /// No description provided for @catCatchTaskCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} task added} other{{count} tasks added}}'**
  String catCatchTaskCount(int count);

  /// No description provided for @catCatchStartAnalysis.
  ///
  /// In en, this message translates to:
  /// **'Analyze'**
  String get catCatchStartAnalysis;

  /// No description provided for @catCatchVideoFolderTitle.
  ///
  /// In en, this message translates to:
  /// **'Video save folder'**
  String get catCatchVideoFolderTitle;

  /// No description provided for @catCatchAudioFolderTitle.
  ///
  /// In en, this message translates to:
  /// **'Audio save folder'**
  String get catCatchAudioFolderTitle;

  /// No description provided for @catCatchRootFolder.
  ///
  /// In en, this message translates to:
  /// **'Root folder'**
  String get catCatchRootFolder;

  /// No description provided for @connectivityTestTitle.
  ///
  /// In en, this message translates to:
  /// **'{title} · Connectivity Test'**
  String connectivityTestTitle(String title);

  /// No description provided for @connectivityTestJsonLabel.
  ///
  /// In en, this message translates to:
  /// **'Test content (JSON)'**
  String get connectivityTestJsonLabel;

  /// No description provided for @connectivityTestJsonHelp.
  ///
  /// In en, this message translates to:
  /// **'You can run or save changes directly. MCP uses read-only tools/list; search tools can change query/count; Todo is read-only by default.'**
  String get connectivityTestJsonHelp;

  /// No description provided for @connectivityTestSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Save failed: {error}'**
  String connectivityTestSaveFailed(String error);

  /// No description provided for @connectivityTestSaved.
  ///
  /// In en, this message translates to:
  /// **'Test content saved'**
  String get connectivityTestSaved;

  /// No description provided for @connectivityTestClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get connectivityTestClose;

  /// No description provided for @connectivityTestSaveContent.
  ///
  /// In en, this message translates to:
  /// **'Save Content'**
  String get connectivityTestSaveContent;

  /// No description provided for @connectivityTestTesting.
  ///
  /// In en, this message translates to:
  /// **'Testing…'**
  String get connectivityTestTesting;

  /// No description provided for @connectivityTestRun.
  ///
  /// In en, this message translates to:
  /// **'Run Test'**
  String get connectivityTestRun;

  /// No description provided for @connectivityTestFailedSummary.
  ///
  /// In en, this message translates to:
  /// **'Test could not be completed'**
  String get connectivityTestFailedSummary;

  /// No description provided for @connectivityTestDurationSeconds.
  ///
  /// In en, this message translates to:
  /// **'{seconds} sec'**
  String connectivityTestDurationSeconds(String seconds);

  /// No description provided for @connectivityTestDurationMilliseconds.
  ///
  /// In en, this message translates to:
  /// **'{milliseconds} ms'**
  String connectivityTestDurationMilliseconds(int milliseconds);

  /// No description provided for @messageSearchTitle.
  ///
  /// In en, this message translates to:
  /// **'Search Messages'**
  String get messageSearchTitle;

  /// No description provided for @messageSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search messages across all conversations...'**
  String get messageSearchHint;

  /// No description provided for @messageSearchInitialState.
  ///
  /// In en, this message translates to:
  /// **'Type a keyword to search messages in all conversations'**
  String get messageSearchInitialState;

  /// No description provided for @messageSearchEmptyState.
  ///
  /// In en, this message translates to:
  /// **'No matching messages found'**
  String get messageSearchEmptyState;

  /// No description provided for @messageSearchNewConversation.
  ///
  /// In en, this message translates to:
  /// **'New conversation'**
  String get messageSearchNewConversation;

  /// No description provided for @messageSearchMatchCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} match} other{{count} matches}}'**
  String messageSearchMatchCount(int count);

  /// No description provided for @filesTabText.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get filesTabText;

  /// No description provided for @filesTabAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get filesTabAudio;

  /// No description provided for @filesTabImages.
  ///
  /// In en, this message translates to:
  /// **'Images'**
  String get filesTabImages;

  /// No description provided for @filesTabVideos.
  ///
  /// In en, this message translates to:
  /// **'Videos'**
  String get filesTabVideos;

  /// No description provided for @filesReorderTabs.
  ///
  /// In en, this message translates to:
  /// **'Reorder Tabs'**
  String get filesReorderTabs;

  /// No description provided for @filesReorderCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get filesReorderCancel;

  /// No description provided for @filesReorderDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get filesReorderDone;

  /// No description provided for @bgTaskCancelled.
  ///
  /// In en, this message translates to:
  /// **'Canceled'**
  String get bgTaskCancelled;

  /// No description provided for @bgTaskAsrError.
  ///
  /// In en, this message translates to:
  /// **'Speech transcription failed: {details}'**
  String bgTaskAsrError(String details);

  /// No description provided for @bgTaskAsrSaveError.
  ///
  /// In en, this message translates to:
  /// **'Saving speech transcription failed: {details}'**
  String bgTaskAsrSaveError(String details);

  /// No description provided for @bgTaskOcrRequestSizeExceeded.
  ///
  /// In en, this message translates to:
  /// **'OCR request JSON size is {encodedBytes} bytes, exceeding the configured limit of {budgetBytes} bytes.'**
  String bgTaskOcrRequestSizeExceeded(int encodedBytes, int budgetBytes);

  /// No description provided for @bgTaskOcrError.
  ///
  /// In en, this message translates to:
  /// **'OCR failed: {details}'**
  String bgTaskOcrError(String details);

  /// No description provided for @bgTaskOcrSaveError.
  ///
  /// In en, this message translates to:
  /// **'Saving OCR results failed: {details}'**
  String bgTaskOcrSaveError(String details);

  /// No description provided for @bgTaskOcrIncompleteError.
  ///
  /// In en, this message translates to:
  /// **'OCR result is incomplete: {details}'**
  String bgTaskOcrIncompleteError(String details);

  /// No description provided for @bgTaskOcrIncompleteFallback.
  ///
  /// In en, this message translates to:
  /// **'Some OCR pages were not completed'**
  String get bgTaskOcrIncompleteFallback;

  /// No description provided for @bgTaskProgressMetrics.
  ///
  /// In en, this message translates to:
  /// **' · phase {phaseElapsedMs} ms · {completedRequests} requests · {completedChunks}/{chunkCount} chunks completed'**
  String bgTaskProgressMetrics(
    String phaseElapsedMs,
    String completedRequests,
    String completedChunks,
    String chunkCount,
  );

  /// No description provided for @bgTaskAsrUploadProgress.
  ///
  /// In en, this message translates to:
  /// **'Uploading audio{chunk} {percent}% · {bytes} bytes{metrics}'**
  String bgTaskAsrUploadProgress(
    String chunk,
    String percent,
    String bytes,
    String metrics,
  );

  /// No description provided for @bgTaskAsrUploadChunk.
  ///
  /// In en, this message translates to:
  /// **'Uploading audio{chunk}{metrics}'**
  String bgTaskAsrUploadChunk(String chunk, String metrics);

  /// No description provided for @bgTaskAsrChunk.
  ///
  /// In en, this message translates to:
  /// **' (chunk {index}/{count})'**
  String bgTaskAsrChunk(String index, String count);

  /// No description provided for @bgTaskAsrTranscribing.
  ///
  /// In en, this message translates to:
  /// **'Transcribing{metrics}'**
  String bgTaskAsrTranscribing(String metrics);

  /// No description provided for @bgTaskAsrTranscribingChunk.
  ///
  /// In en, this message translates to:
  /// **'Transcribing (chunk {index}/{count}){metrics}'**
  String bgTaskAsrTranscribingChunk(String index, String count, String metrics);

  /// No description provided for @bgTaskAsrReceivingChunk.
  ///
  /// In en, this message translates to:
  /// **'Transcribing (receiving chunk {index}/{count}){metrics}'**
  String bgTaskAsrReceivingChunk(String index, String count, String metrics);

  /// No description provided for @bgTaskAsrReceiveProgress.
  ///
  /// In en, this message translates to:
  /// **'Receiving result {percent}%{metrics}'**
  String bgTaskAsrReceiveProgress(String percent, String metrics);

  /// No description provided for @bgTaskAsrReceive.
  ///
  /// In en, this message translates to:
  /// **'Receiving result'**
  String get bgTaskAsrReceive;

  /// No description provided for @bgTaskAsrCompletedChunks.
  ///
  /// In en, this message translates to:
  /// **'Transcribing ({index}/{count} chunks completed){metrics}'**
  String bgTaskAsrCompletedChunks(String index, String count, String metrics);

  /// No description provided for @bgTaskAsrChunkReturned.
  ///
  /// In en, this message translates to:
  /// **'Transcribing (chunk {index}/{count} returned){metrics}'**
  String bgTaskAsrChunkReturned(String index, String count, String metrics);

  /// No description provided for @bgTaskOcrUploadPageProgress.
  ///
  /// In en, this message translates to:
  /// **'Image {index}/{total} {percent}%'**
  String bgTaskOcrUploadPageProgress(
    String index,
    String total,
    String percent,
  );

  /// No description provided for @bgTaskOcrUploadPagesProgress.
  ///
  /// In en, this message translates to:
  /// **'Uploading {details}'**
  String bgTaskOcrUploadPagesProgress(String details);

  /// No description provided for @bgTaskOcrUploadProgress.
  ///
  /// In en, this message translates to:
  /// **'Uploading images {percent}%'**
  String bgTaskOcrUploadProgress(String percent);

  /// No description provided for @bgTaskAsrCheckpointUncertain.
  ///
  /// In en, this message translates to:
  /// **'ASR recovery checkpoint could not be saved; the request outcome is uncertain and the task was stopped: {details}'**
  String bgTaskAsrCheckpointUncertain(String details);

  /// No description provided for @bgTaskAsrCheckpointNotSent.
  ///
  /// In en, this message translates to:
  /// **'ASR recovery checkpoint could not be saved; this chunk was not sent and can be retried after fixing local storage: {details}'**
  String bgTaskAsrCheckpointNotSent(String details);

  /// No description provided for @bgTaskAsrCheckpointCancelled.
  ///
  /// In en, this message translates to:
  /// **'ASR chunk state could not be saved before cancellation; this chunk outcome remains uncertain: {details}'**
  String bgTaskAsrCheckpointCancelled(String details);

  /// No description provided for @bgTaskAsrRetryAudioSaveError.
  ///
  /// In en, this message translates to:
  /// **'Could not save ASR retry audio; the task was not sent: {details}'**
  String bgTaskAsrRetryAudioSaveError(String details);

  /// No description provided for @bgTaskAsrBatchAudioSaveError.
  ///
  /// In en, this message translates to:
  /// **'Another audio file could not be saved; sending was canceled'**
  String get bgTaskAsrBatchAudioSaveError;

  /// No description provided for @bgTaskOcrResultIncomplete.
  ///
  /// In en, this message translates to:
  /// **'OCR returned an incomplete result (finish_reason={finishReason})'**
  String bgTaskOcrResultIncomplete(String finishReason);

  /// No description provided for @ocrResultPageHeading.
  ///
  /// In en, this message translates to:
  /// **'Image {index}'**
  String ocrResultPageHeading(String index);

  /// No description provided for @ocrResultPageHeadingWithName.
  ///
  /// In en, this message translates to:
  /// **'Image {index}: {name}'**
  String ocrResultPageHeadingWithName(String index, String name);

  /// No description provided for @ocrPartialResultSuffix.
  ///
  /// In en, this message translates to:
  /// **' (partial result)'**
  String get ocrPartialResultSuffix;

  /// No description provided for @bgTaskOcrPagesIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Some images were not fully recognized: {details}'**
  String bgTaskOcrPagesIncomplete(String details);

  /// No description provided for @bgTaskOcrPageIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Image {index}: incomplete result'**
  String bgTaskOcrPageIncomplete(String index);

  /// No description provided for @bgTaskOcrPageFailed.
  ///
  /// In en, this message translates to:
  /// **'Image {index}: recognition failed'**
  String bgTaskOcrPageFailed(String index);

  /// No description provided for @bgTaskOcrPageFailureSeparator.
  ///
  /// In en, this message translates to:
  /// **'; '**
  String get bgTaskOcrPageFailureSeparator;

  /// No description provided for @bgTaskInterruptedOnRestart.
  ///
  /// In en, this message translates to:
  /// **'Interrupted when the app restarted'**
  String get bgTaskInterruptedOnRestart;

  /// No description provided for @bgTaskOcrErrorDetailsHidden.
  ///
  /// In en, this message translates to:
  /// **'OCR error details were hidden'**
  String get bgTaskOcrErrorDetailsHidden;

  /// No description provided for @bgTaskErrorDetailsHidden.
  ///
  /// In en, this message translates to:
  /// **'Error details were hidden'**
  String get bgTaskErrorDetailsHidden;

  /// No description provided for @notificationBannerTaskCompletedHeading.
  ///
  /// In en, this message translates to:
  /// **'Task completed'**
  String get notificationBannerTaskCompletedHeading;

  /// No description provided for @notificationBannerTaskFailedHeading.
  ///
  /// In en, this message translates to:
  /// **'Task failed'**
  String get notificationBannerTaskFailedHeading;

  /// No description provided for @notificationTaskCompletedTitle.
  ///
  /// In en, this message translates to:
  /// **'Task completed: {typeLabel}'**
  String notificationTaskCompletedTitle(String typeLabel);

  /// No description provided for @notificationTaskFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Task failed: {typeLabel}'**
  String notificationTaskFailedTitle(String typeLabel);

  /// No description provided for @notificationTaskCompletedBody.
  ///
  /// In en, this message translates to:
  /// **'{title} completed'**
  String notificationTaskCompletedBody(String title);

  /// No description provided for @notificationTaskFailedBody.
  ///
  /// In en, this message translates to:
  /// **'{title} failed: {error}'**
  String notificationTaskFailedBody(String title, String error);

  /// No description provided for @notificationGroupSummary.
  ///
  /// In en, this message translates to:
  /// **'{typeLabel}: {completedCount} completed, {failedCount} failed'**
  String notificationGroupSummary(
    String typeLabel,
    int completedCount,
    int failedCount,
  );

  /// No description provided for @notificationSystemTypeTask.
  ///
  /// In en, this message translates to:
  /// **'Task'**
  String get notificationSystemTypeTask;

  /// No description provided for @notificationSystemTypeSynthesis.
  ///
  /// In en, this message translates to:
  /// **'Synthesis'**
  String get notificationSystemTypeSynthesis;

  /// No description provided for @notificationSystemTypeDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get notificationSystemTypeDownload;

  /// No description provided for @notificationSystemTypeFlow.
  ///
  /// In en, this message translates to:
  /// **'Flow'**
  String get notificationSystemTypeFlow;

  /// No description provided for @notificationSystemTypeConversation.
  ///
  /// In en, this message translates to:
  /// **'Conversation'**
  String get notificationSystemTypeConversation;

  /// No description provided for @notificationSystemTypeUnknown.
  ///
  /// In en, this message translates to:
  /// **'Task'**
  String get notificationSystemTypeUnknown;

  /// No description provided for @notificationTaskFlowInterrupted.
  ///
  /// In en, this message translates to:
  /// **'This flow was interrupted and needs manual recovery.'**
  String get notificationTaskFlowInterrupted;

  /// No description provided for @notificationUnknownError.
  ///
  /// In en, this message translates to:
  /// **'Unknown error'**
  String get notificationUnknownError;

  /// No description provided for @desktopTrayTooltip.
  ///
  /// In en, this message translates to:
  /// **'Stroom is running in the background'**
  String get desktopTrayTooltip;

  /// No description provided for @desktopTrayOpen.
  ///
  /// In en, this message translates to:
  /// **'Open Stroom'**
  String get desktopTrayOpen;

  /// No description provided for @desktopTrayShowMainWindow.
  ///
  /// In en, this message translates to:
  /// **'Show Main Window'**
  String get desktopTrayShowMainWindow;

  /// No description provided for @desktopTrayQuitStroom.
  ///
  /// In en, this message translates to:
  /// **'Quit Stroom'**
  String get desktopTrayQuitStroom;

  /// No description provided for @providerPresetExaDescription.
  ///
  /// In en, this message translates to:
  /// **'Search the web, extract page content, and support in-depth research through Exa MCP, with semantic and keyword search.'**
  String get providerPresetExaDescription;

  /// No description provided for @providerPresetExaApiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Get an API key from the Exa website.'**
  String get providerPresetExaApiKeyHint;

  /// No description provided for @providerPresetTavilyDescription.
  ///
  /// In en, this message translates to:
  /// **'An AI-native search engine for real-time web search optimized for large language models.'**
  String get providerPresetTavilyDescription;

  /// No description provided for @providerPresetTavilyApiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Get an API key from Tavily. It supports ?tavilyApiKey= or an Authorization: Bearer header.'**
  String get providerPresetTavilyApiKeyHint;

  /// No description provided for @providerPresetJinaDescription.
  ///
  /// In en, this message translates to:
  /// **'A multimodal AI service for extracting web content, generating embeddings, and retrieving search results.'**
  String get providerPresetJinaDescription;

  /// No description provided for @providerPresetJinaApiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Get a Jina AI API key (Bearer token) from its website.'**
  String get providerPresetJinaApiKeyHint;

  /// No description provided for @providerPresetFirecrawlDescription.
  ///
  /// In en, this message translates to:
  /// **'A web crawling and extraction service that turns pages into clean Markdown or structured data.'**
  String get providerPresetFirecrawlDescription;

  /// No description provided for @providerPresetFirecrawlApiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Get a Firecrawl API key, or try it without a key with the free tier limits.'**
  String get providerPresetFirecrawlApiKeyHint;

  /// No description provided for @providerPresetZhipuDescription.
  ///
  /// In en, this message translates to:
  /// **'Zhipu AI’s web reader MCP service for fetching and understanding web pages.'**
  String get providerPresetZhipuDescription;

  /// No description provided for @providerPresetZhipuApiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Get an API key (Bearer token) from the Zhipu AI Open Platform.'**
  String get providerPresetZhipuApiKeyHint;

  /// No description provided for @providerPresetBraveSearchDescription.
  ///
  /// In en, this message translates to:
  /// **'A privacy-focused independent search engine with high-quality web results.'**
  String get providerPresetBraveSearchDescription;

  /// No description provided for @providerPresetBraveSearchApiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Get an API key from the Brave Search website.'**
  String get providerPresetBraveSearchApiKeyHint;

  /// No description provided for @providerPresetBochaDescription.
  ///
  /// In en, this message translates to:
  /// **'Bocha AI web search provides intelligent search results for Chinese-language pages.'**
  String get providerPresetBochaDescription;

  /// No description provided for @providerPresetBochaApiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Get an API key (Bearer token) from the Bocha AI Open Platform.'**
  String get providerPresetBochaApiKeyHint;

  /// No description provided for @providerPresetQueritDescription.
  ///
  /// In en, this message translates to:
  /// **'Querit AI search offers intelligent search and content discovery.'**
  String get providerPresetQueritDescription;

  /// No description provided for @providerPresetQueritApiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Get an API key (Bearer token) from the Querit website.'**
  String get providerPresetQueritApiKeyHint;

  /// No description provided for @providerPresetSearxngDescription.
  ///
  /// In en, this message translates to:
  /// **'A self-hosted metasearch engine that aggregates search sources with a focus on privacy.'**
  String get providerPresetSearxngDescription;

  /// No description provided for @providerPresetSearxngApiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Set your SearXNG instance URL (for example, http://your-instance:8080); an API key is optional.'**
  String get providerPresetSearxngApiKeyHint;

  /// No description provided for @ttsErrorSynthesisFailed.
  ///
  /// In en, this message translates to:
  /// **'TTS synthesis failed: {details}'**
  String ttsErrorSynthesisFailed(String details);

  /// No description provided for @ttsErrorOriginalError.
  ///
  /// In en, this message translates to:
  /// **'\nOriginal error: {details}'**
  String ttsErrorOriginalError(String details);

  /// No description provided for @ttsErrorNetworkConnectionTimeout.
  ///
  /// In en, this message translates to:
  /// **'Network connection timed out. Check your network or API address.'**
  String get ttsErrorNetworkConnectionTimeout;

  /// No description provided for @ttsErrorServerResponseTimeout.
  ///
  /// In en, this message translates to:
  /// **'The server response timed out. Try again later.'**
  String get ttsErrorServerResponseTimeout;

  /// No description provided for @ttsErrorConnectionFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to connect to the server ({details})'**
  String ttsErrorConnectionFailed(String details);

  /// No description provided for @ttsErrorWebConnectionGuidance.
  ///
  /// In en, this message translates to:
  /// **'Unable to connect to the server. Common causes in the web app: CORS restrictions or an incorrect API address. {details}'**
  String ttsErrorWebConnectionGuidance(String details);

  /// No description provided for @ttsErrorApiResponse.
  ///
  /// In en, this message translates to:
  /// **'API returned an error (HTTP {status}{body})'**
  String ttsErrorApiResponse(String body, String status);

  /// No description provided for @ttsErrorConnectTimeout.
  ///
  /// In en, this message translates to:
  /// **'Connection timed out. Check your network{details}'**
  String ttsErrorConnectTimeout(String details);

  /// No description provided for @ttsErrorReceiveTimeout.
  ///
  /// In en, this message translates to:
  /// **'Receive timed out; the server is responding slowly{details}'**
  String ttsErrorReceiveTimeout(String details);

  /// No description provided for @ttsErrorInvalidApiKey.
  ///
  /// In en, this message translates to:
  /// **'API key is invalid or permission denied (HTTP {status}): {body}{details}'**
  String ttsErrorInvalidApiKey(String body, String details, String status);

  /// No description provided for @ttsErrorTooManyRequests.
  ///
  /// In en, this message translates to:
  /// **'Too many requests; try again later (HTTP {status}){details}'**
  String ttsErrorTooManyRequests(String details, String status);

  /// No description provided for @ttsErrorEndpointNotFound.
  ///
  /// In en, this message translates to:
  /// **'API endpoint not found (HTTP {status}): {body}\nCheck that the API base URL is correct{details}'**
  String ttsErrorEndpointNotFound(String body, String details, String status);

  /// No description provided for @ttsErrorServerInternal.
  ///
  /// In en, this message translates to:
  /// **'Internal server error (HTTP {status}): {body}{details}'**
  String ttsErrorServerInternal(String body, String details, String status);

  /// No description provided for @ttsErrorServerResponse.
  ///
  /// In en, this message translates to:
  /// **'Server returned an error (HTTP {status}): {body}{details}'**
  String ttsErrorServerResponse(String body, String details, String status);

  /// No description provided for @ttsErrorRequestCancelled.
  ///
  /// In en, this message translates to:
  /// **'Request cancelled{details}'**
  String ttsErrorRequestCancelled(String details);

  /// No description provided for @ttsErrorWebNetworkGuidance.
  ///
  /// In en, this message translates to:
  /// **'Unable to connect to the server. Common causes in the web app: CORS restrictions or an incorrect API address. Check that the provider API address is correct and that the server allows cross-origin requests.{details}'**
  String ttsErrorWebNetworkGuidance(String details);

  /// No description provided for @ttsErrorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network error: {details}'**
  String ttsErrorNetwork(String details);

  /// No description provided for @ttsErrorUnknownNetwork.
  ///
  /// In en, this message translates to:
  /// **'Unknown network error'**
  String get ttsErrorUnknownNetwork;

  /// No description provided for @ttsErrorNoResponseBody.
  ///
  /// In en, this message translates to:
  /// **'No response body'**
  String get ttsErrorNoResponseBody;

  /// No description provided for @ttsErrorStreamingSynthesisFailed.
  ///
  /// In en, this message translates to:
  /// **'Streaming synthesis failed: {details}'**
  String ttsErrorStreamingSynthesisFailed(String details);

  /// No description provided for @mermaidEditorTitle.
  ///
  /// In en, this message translates to:
  /// **'Mermaid Chart Editor'**
  String get mermaidEditorTitle;

  /// No description provided for @mermaidEditorModeEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get mermaidEditorModeEdit;

  /// No description provided for @mermaidEditorModeSplit.
  ///
  /// In en, this message translates to:
  /// **'Edit + Preview'**
  String get mermaidEditorModeSplit;

  /// No description provided for @mermaidEditorModePreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get mermaidEditorModePreview;

  /// No description provided for @mermaidEditorSwitchViewMode.
  ///
  /// In en, this message translates to:
  /// **'Switch view mode'**
  String get mermaidEditorSwitchViewMode;

  /// No description provided for @mermaidEditorSaveToTextStorage.
  ///
  /// In en, this message translates to:
  /// **'Save to Text Storage'**
  String get mermaidEditorSaveToTextStorage;

  /// No description provided for @mermaidEditorEmptyChart.
  ///
  /// In en, this message translates to:
  /// **'Chart content is empty and cannot be saved'**
  String get mermaidEditorEmptyChart;

  /// No description provided for @mermaidEditorSaveChartTitle.
  ///
  /// In en, this message translates to:
  /// **'Save chart'**
  String get mermaidEditorSaveChartTitle;

  /// No description provided for @mermaidEditorSaveFolderGuidance.
  ///
  /// In en, this message translates to:
  /// **'Choose or create a folder to save the .mmd chart file'**
  String get mermaidEditorSaveFolderGuidance;

  /// No description provided for @mermaidEditorFileNameHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a filename (.mmd added automatically)'**
  String get mermaidEditorFileNameHint;

  /// No description provided for @mermaidEditorEmptyFileName.
  ///
  /// In en, this message translates to:
  /// **'Filename cannot be empty'**
  String get mermaidEditorEmptyFileName;

  /// No description provided for @mermaidEditorSavedToTextStorage.
  ///
  /// In en, this message translates to:
  /// **'Saved to text storage: {path}'**
  String mermaidEditorSavedToTextStorage(String path);

  /// No description provided for @mermaidEditorSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Save failed: {error}'**
  String mermaidEditorSaveFailed(String error);

  /// No description provided for @mermaidEditorSwapPreviewAndEditor.
  ///
  /// In en, this message translates to:
  /// **'Swap preview and editor panels'**
  String get mermaidEditorSwapPreviewAndEditor;

  /// No description provided for @mermaidEditorCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Mermaid code'**
  String get mermaidEditorCodeLabel;

  /// No description provided for @mermaidEditorCodeHint.
  ///
  /// In en, this message translates to:
  /// **'Enter Mermaid code...'**
  String get mermaidEditorCodeHint;

  /// No description provided for @mermaidEditorSplitCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get mermaidEditorSplitCodeLabel;

  /// No description provided for @sseConnectionFailedWithStatus.
  ///
  /// In en, this message translates to:
  /// **'SSE connection failed (HTTP {statusCode}: {statusText})'**
  String sseConnectionFailedWithStatus(int statusCode, String statusText);

  /// No description provided for @sseConnectionFailedWithoutStatusText.
  ///
  /// In en, this message translates to:
  /// **'SSE connection failed (HTTP {statusCode})'**
  String sseConnectionFailedWithoutStatusText(int statusCode);

  /// No description provided for @sseConnectionUnavailable.
  ///
  /// In en, this message translates to:
  /// **'SSE connection failed: unable to connect to server'**
  String get sseConnectionUnavailable;

  /// No description provided for @sseHttpRequestFailed.
  ///
  /// In en, this message translates to:
  /// **'HTTP request failed (HTTP {statusCode}: {statusText})'**
  String sseHttpRequestFailed(int statusCode, String statusText);

  /// No description provided for @sseRequestFailed.
  ///
  /// In en, this message translates to:
  /// **'Request failed'**
  String get sseRequestFailed;

  /// No description provided for @sseNetworkRequestFailed.
  ///
  /// In en, this message translates to:
  /// **'Network request failed'**
  String get sseNetworkRequestFailed;

  /// No description provided for @sseNetworkRequestFailedWithStatus.
  ///
  /// In en, this message translates to:
  /// **'Network request failed (HTTP {statusCode}: {statusText})'**
  String sseNetworkRequestFailedWithStatus(int statusCode, String statusText);

  /// No description provided for @sseNetworkRequestFailedWithoutStatusText.
  ///
  /// In en, this message translates to:
  /// **'Network request failed (HTTP {statusCode})'**
  String sseNetworkRequestFailedWithoutStatusText(int statusCode);

  /// No description provided for @sseNetworkConnectionUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Network request failed: unable to connect to server'**
  String get sseNetworkConnectionUnavailable;

  /// No description provided for @sseRequestCancelled.
  ///
  /// In en, this message translates to:
  /// **'Request cancelled'**
  String get sseRequestCancelled;

  /// No description provided for @startupSafetyTitle.
  ///
  /// In en, this message translates to:
  /// **'Data safety protection'**
  String get startupSafetyTitle;

  /// No description provided for @startupSafetyExportButton.
  ///
  /// In en, this message translates to:
  /// **'Export data'**
  String get startupSafetyExportButton;

  /// No description provided for @startupSafetyExitButton.
  ///
  /// In en, this message translates to:
  /// **'Exit app'**
  String get startupSafetyExitButton;

  /// No description provided for @startupSafetyUpdateButton.
  ///
  /// In en, this message translates to:
  /// **'Update app'**
  String get startupSafetyUpdateButton;

  /// No description provided for @startupSafetyRollbackButton.
  ///
  /// In en, this message translates to:
  /// **'Return to previous version'**
  String get startupSafetyRollbackButton;

  /// No description provided for @startupSafetyRollbackNoCandidate.
  ///
  /// In en, this message translates to:
  /// **'No direct installer was found for the recorded version. Export your data and install that version manually.'**
  String get startupSafetyRollbackNoCandidate;

  /// No description provided for @startupSafetyRollbackRecommended.
  ///
  /// In en, this message translates to:
  /// **'Recommended version recorded before the failed update'**
  String get startupSafetyRollbackRecommended;

  /// No description provided for @startupSafetyRollbackReleaseNotes.
  ///
  /// In en, this message translates to:
  /// **'Release notes'**
  String get startupSafetyRollbackReleaseNotes;

  /// No description provided for @startupSafetyRollbackNoReleaseNotes.
  ///
  /// In en, this message translates to:
  /// **'No release notes are available.'**
  String get startupSafetyRollbackNoReleaseNotes;

  /// No description provided for @startupSafetyRollbackConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm version recovery'**
  String get startupSafetyRollbackConfirmTitle;

  /// No description provided for @startupSafetyRollbackConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'This will download and open version {version}. Export your data first. The operating system may refuse to install an older build. Stroom will not bypass installer restrictions.'**
  String startupSafetyRollbackConfirmMessage(String version);

  /// No description provided for @startupSafetyRollbackContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get startupSafetyRollbackContinue;

  /// No description provided for @startupSafetyUpdateAttemptUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The update attempt could not be recorded, so the installer was not started. Check storage permissions and try again.'**
  String get startupSafetyUpdateAttemptUnavailable;

  /// No description provided for @startupSafetyCheckingUpdates.
  ///
  /// In en, this message translates to:
  /// **'Checking for updates...'**
  String get startupSafetyCheckingUpdates;

  /// No description provided for @startupSafetyUpToDate.
  ///
  /// In en, this message translates to:
  /// **'You\'re up to date'**
  String get startupSafetyUpToDate;

  /// No description provided for @startupSafetyNewerDataVersion.
  ///
  /// In en, this message translates to:
  /// **'This data was created by a newer version of the app ({version}).\n\nThis app version cannot safely read the data. Install the latest version to continue. Your data has not been changed.'**
  String startupSafetyNewerDataVersion(String version);

  /// No description provided for @startupSafetyStatusUnreadable.
  ///
  /// In en, this message translates to:
  /// **'The data safety status could not be confirmed (the status marker could not be read or was invalid).\n\nTo avoid overwriting a possible frozen state, startup has been blocked without repairing data or migrating formats. First export your data file, then exit the app, repair the status marker, and try again.'**
  String get startupSafetyStatusUnreadable;

  /// No description provided for @startupSafetyMigrationFailedNoChanges.
  ///
  /// In en, this message translates to:
  /// **'Data format migration failed ({part}).\n\nTo protect your data, no changes were made. Return to the previous app version, or wait for a fixed version before upgrading.'**
  String startupSafetyMigrationFailedNoChanges(String part);

  /// No description provided for @startupSafetyMigrationFailedRestored.
  ///
  /// In en, this message translates to:
  /// **'Data format migration failed ({part}).\n\nYour data was restored to its pre-migration state. To protect it, return to the previous app version, or wait for a fixed version before upgrading.'**
  String startupSafetyMigrationFailedRestored(String part);

  /// No description provided for @startupSafetyDataCorrupted.
  ///
  /// In en, this message translates to:
  /// **'Data is damaged and could not be repaired automatically.\n\nThe app has been frozen to prevent further damage. Export your data file, then import it manually or reinstall.'**
  String get startupSafetyDataCorrupted;

  /// No description provided for @startupSafetyPreferencesUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The app could not read preferences required for startup checks, so startup has been blocked to protect your data.\n\nCheck storage space or permissions, then reopen the app.'**
  String get startupSafetyPreferencesUnavailable;

  /// No description provided for @startupSafetyValidationUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The app could not complete its startup data-safety check, so startup has been blocked to protect your data.\n\nCheck browser settings, then reopen the app.'**
  String get startupSafetyValidationUnavailable;

  /// No description provided for @startupSafetyCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Startup check failed: {detail}'**
  String startupSafetyCheckFailed(String detail);

  /// No description provided for @startupSafetyStatusUnreadableAfterChecks.
  ///
  /// In en, this message translates to:
  /// **'The data safety status could not be confirmed after startup checks (the status marker could not be read or was invalid).\n\nStartup has stopped to avoid making further data changes. Export your data file, exit the app, repair the status marker, and try again.'**
  String get startupSafetyStatusUnreadableAfterChecks;

  /// No description provided for @catCatchConnectionTimeout.
  ///
  /// In en, this message translates to:
  /// **'Connection timed out. Check your network or server status.'**
  String get catCatchConnectionTimeout;

  /// No description provided for @catCatchSendTimeout.
  ///
  /// In en, this message translates to:
  /// **'The request timed out while sending.'**
  String get catCatchSendTimeout;

  /// No description provided for @catCatchReceiveTimeout.
  ///
  /// In en, this message translates to:
  /// **'The response timed out because the server is taking too long.'**
  String get catCatchReceiveTimeout;

  /// No description provided for @catCatchCannotConnect.
  ///
  /// In en, this message translates to:
  /// **'Could not connect to the server.'**
  String get catCatchCannotConnect;

  /// No description provided for @catCatchConnectionError.
  ///
  /// In en, this message translates to:
  /// **'Could not connect to the server. Check that the URL is correct.'**
  String get catCatchConnectionError;

  /// No description provided for @catCatchBadCertificate.
  ///
  /// In en, this message translates to:
  /// **'The server certificate could not be verified.'**
  String get catCatchBadCertificate;

  /// No description provided for @catCatchBadResponse.
  ///
  /// In en, this message translates to:
  /// **'The server returned an error (HTTP {statusCode})'**
  String catCatchBadResponse(int statusCode);

  /// No description provided for @catCatchRequestCancelled.
  ///
  /// In en, this message translates to:
  /// **'The request was cancelled.'**
  String get catCatchRequestCancelled;

  /// No description provided for @catCatchNetworkError.
  ///
  /// In en, this message translates to:
  /// **'Network error: {message}'**
  String catCatchNetworkError(String message);

  /// No description provided for @catCatchUnknownError.
  ///
  /// In en, this message translates to:
  /// **'Unknown error'**
  String get catCatchUnknownError;

  /// No description provided for @catCatchOriginalError.
  ///
  /// In en, this message translates to:
  /// **'Original error: {message}'**
  String catCatchOriginalError(String message);

  /// No description provided for @catCatchWebDownloadHint.
  ///
  /// In en, this message translates to:
  /// **'Web browsers cannot download media files directly.'**
  String get catCatchWebDownloadHint;

  /// No description provided for @catCatchWebInstallExtension.
  ///
  /// In en, this message translates to:
  /// **'Install the CatCatch browser extension and try again.'**
  String get catCatchWebInstallExtension;

  /// No description provided for @catCatchWebAuthorAttribution.
  ///
  /// In en, this message translates to:
  /// **'Author: 笨笨猫 (xifangczy). Free and open source.'**
  String get catCatchWebAuthorAttribution;

  /// No description provided for @catCatchWebOfficialWarning.
  ///
  /// In en, this message translates to:
  /// **'Make sure it is the author’s version; avoid paid or imitation versions.'**
  String get catCatchWebOfficialWarning;

  /// No description provided for @catCatchWebGitHubAddress.
  ///
  /// In en, this message translates to:
  /// **'GitHub: https://github.com/xifangczy/cat-catch'**
  String get catCatchWebGitHubAddress;

  /// No description provided for @catCatchLoginRequired.
  ///
  /// In en, this message translates to:
  /// **'This feature requires a signed-in account. Sign in using the browser in the top-right corner.'**
  String get catCatchLoginRequired;

  /// No description provided for @catCatchNoUsableMedia.
  ///
  /// In en, this message translates to:
  /// **'No usable media resource was found. Check the URL and make sure the website is reachable.'**
  String get catCatchNoUsableMedia;

  /// No description provided for @catCatchRedownloadFileMissing.
  ///
  /// In en, this message translates to:
  /// **'The download failed because the downloaded file is missing.'**
  String get catCatchRedownloadFileMissing;

  /// No description provided for @catCatchRedownloadPathEmpty.
  ///
  /// In en, this message translates to:
  /// **'The download failed because the downloaded file path is empty.'**
  String get catCatchRedownloadPathEmpty;

  /// No description provided for @catCatchWebBrowserRequired.
  ///
  /// In en, this message translates to:
  /// **'This page cannot expose its resources without a browser environment. Try using the feature on mobile or desktop, or paste a direct video or audio file URL.'**
  String get catCatchWebBrowserRequired;

  /// No description provided for @catCatchPlaylistNoSegments.
  ///
  /// In en, this message translates to:
  /// **'The playlist has no downloadable segments.'**
  String get catCatchPlaylistNoSegments;

  /// No description provided for @catCatchDownloadedSourceMissing.
  ///
  /// In en, this message translates to:
  /// **'The downloaded source file is missing. Please download it again.'**
  String get catCatchDownloadedSourceMissing;

  /// No description provided for @appLogPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Application logs'**
  String get appLogPageTitle;

  /// No description provided for @appLogRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get appLogRefresh;

  /// No description provided for @appLogCleanupOldLogs.
  ///
  /// In en, this message translates to:
  /// **'Clean up old logs'**
  String get appLogCleanupOldLogs;

  /// No description provided for @appLogCleanupDone.
  ///
  /// In en, this message translates to:
  /// **'Old logs were cleaned up'**
  String get appLogCleanupDone;

  /// Explains the automatic log retention policy.
  ///
  /// In en, this message translates to:
  /// **'Log retention: Only the most recent {days} days are kept. Logs older than {days} days are cleaned automatically.'**
  String appLogRetentionNotice(int days);

  /// No description provided for @appLogWebUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Local logs are not supported on web'**
  String get appLogWebUnsupported;

  /// No description provided for @appLogNoFiles.
  ///
  /// In en, this message translates to:
  /// **'No log files yet'**
  String get appLogNoFiles;

  /// Status shown while the log list retries loading.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Refreshing automatically (attempt {count})...} other{Refreshing automatically (attempts {count})...}}'**
  String appLogAutoRefresh(int count);

  /// No description provided for @appLogWillBeCreated.
  ///
  /// In en, this message translates to:
  /// **'Logs are generated while the app is running'**
  String get appLogWillBeCreated;

  /// No description provided for @appLogExport.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get appLogExport;

  /// No description provided for @appLogDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get appLogDelete;

  /// No description provided for @appLogDeleteUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Deletion could not be confirmed.'**
  String get appLogDeleteUnconfirmed;

  /// No description provided for @appLogConfirmDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm deletion'**
  String get appLogConfirmDeleteTitle;

  /// Confirmation message for deleting a log file.
  ///
  /// In en, this message translates to:
  /// **'Delete log file \"{fileName}\"?'**
  String appLogConfirmDeleteMessage(String fileName);

  /// No description provided for @appLogCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get appLogCancel;

  /// Error shown when loading the log file list fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to load log file list: {error}'**
  String appLogLoadFilesError(Object error);

  /// Error shown when an existing log file cannot be read.
  ///
  /// In en, this message translates to:
  /// **'Log file \"{fileName}\" exists but could not be read; it may be corrupted'**
  String appLogReadFileUnreadable(String fileName);

  /// Error shown when a log file is missing.
  ///
  /// In en, this message translates to:
  /// **'Log file \"{fileName}\" was not found; it may have been cleaned up'**
  String appLogReadFileMissing(String fileName);

  /// Error shown when reading a log file fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to read log file: {error}'**
  String appLogReadFileError(Object error);

  /// Status shown after deleting a log file.
  ///
  /// In en, this message translates to:
  /// **'Deleted: {fileName}'**
  String appLogDeleteDone(String fileName);

  /// Error shown when deleting a log file fails.
  ///
  /// In en, this message translates to:
  /// **'Delete failed: {error}'**
  String appLogDeleteError(Object error);

  /// Error shown when the log file to export is missing.
  ///
  /// In en, this message translates to:
  /// **'Log file \"{fileName}\" was not found'**
  String appLogExportMissing(String fileName);

  /// Status shown after copying a log file path.
  ///
  /// In en, this message translates to:
  /// **'Path copied: {filePath}'**
  String appLogPathCopied(String filePath);

  /// Error shown when exporting a log file fails.
  ///
  /// In en, this message translates to:
  /// **'Export failed: {error}'**
  String appLogExportError(Object error);

  /// Number of lines in the log file.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} line} other{{count} lines}}'**
  String appLogLineCount(int count);

  /// No description provided for @appLogCopyAll.
  ///
  /// In en, this message translates to:
  /// **'Copy all'**
  String get appLogCopyAll;

  /// No description provided for @appLogStructuredView.
  ///
  /// In en, this message translates to:
  /// **'Structured view'**
  String get appLogStructuredView;

  /// No description provided for @appLogRawView.
  ///
  /// In en, this message translates to:
  /// **'Raw view'**
  String get appLogRawView;

  /// Error shown when copying log content fails.
  ///
  /// In en, this message translates to:
  /// **'Copy failed: {error}'**
  String appLogCopyError(Object error);

  /// No description provided for @appLogCopyDone.
  ///
  /// In en, this message translates to:
  /// **'Copied all log content'**
  String get appLogCopyDone;

  /// No description provided for @appLogSettings.
  ///
  /// In en, this message translates to:
  /// **'Log settings'**
  String get appLogSettings;

  /// No description provided for @appLogSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Application log settings'**
  String get appLogSettingsTitle;

  /// No description provided for @appLogStorageUsage.
  ///
  /// In en, this message translates to:
  /// **'{count} files · {size} used'**
  String appLogStorageUsage(int count, String size);

  /// No description provided for @appLogRetentionDays.
  ///
  /// In en, this message translates to:
  /// **'Keep logs for'**
  String get appLogRetentionDays;

  /// No description provided for @appLogDays.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{# day} other{# days}}'**
  String appLogDays(int count);

  /// No description provided for @appLogMinimumLevel.
  ///
  /// In en, this message translates to:
  /// **'Minimum detail level'**
  String get appLogMinimumLevel;

  /// No description provided for @appLogStorageLimit.
  ///
  /// In en, this message translates to:
  /// **'Maximum log storage'**
  String get appLogStorageLimit;

  /// No description provided for @appLogUnlimited.
  ///
  /// In en, this message translates to:
  /// **'Unlimited'**
  String get appLogUnlimited;

  /// No description provided for @appLogSettingsHelp.
  ///
  /// In en, this message translates to:
  /// **'Older logs and logs over the storage limit are removed automatically. The current hourly file is kept.'**
  String get appLogSettingsHelp;

  /// No description provided for @appLogSettingsSaved.
  ///
  /// In en, this message translates to:
  /// **'Log settings saved'**
  String get appLogSettingsSaved;

  /// No description provided for @appLogSettingsError.
  ///
  /// In en, this message translates to:
  /// **'Could not save log settings: {error}'**
  String appLogSettingsError(Object error);

  /// No description provided for @appLogSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get appLogSave;

  /// No description provided for @appLogLevelDebug.
  ///
  /// In en, this message translates to:
  /// **'Debug · most detail'**
  String get appLogLevelDebug;

  /// No description provided for @appLogLevelInfo.
  ///
  /// In en, this message translates to:
  /// **'Info'**
  String get appLogLevelInfo;

  /// No description provided for @appLogLevelWarning.
  ///
  /// In en, this message translates to:
  /// **'Warning'**
  String get appLogLevelWarning;

  /// No description provided for @appLogLevelError.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get appLogLevelError;

  /// No description provided for @appLogFilter.
  ///
  /// In en, this message translates to:
  /// **'Filter log entries'**
  String get appLogFilter;

  /// No description provided for @appLogSearch.
  ///
  /// In en, this message translates to:
  /// **'Keyword'**
  String get appLogSearch;

  /// No description provided for @appLogSource.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get appLogSource;

  /// No description provided for @appLogLevel.
  ///
  /// In en, this message translates to:
  /// **'Level'**
  String get appLogLevel;

  /// No description provided for @appLogAnyLevel.
  ///
  /// In en, this message translates to:
  /// **'Any level'**
  String get appLogAnyLevel;

  /// No description provided for @appLogFromTime.
  ///
  /// In en, this message translates to:
  /// **'From'**
  String get appLogFromTime;

  /// No description provided for @appLogUntilTime.
  ///
  /// In en, this message translates to:
  /// **'Until'**
  String get appLogUntilTime;

  /// No description provided for @appLogClearFilters.
  ///
  /// In en, this message translates to:
  /// **'Clear filters'**
  String get appLogClearFilters;

  /// No description provided for @appLogNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No entries match these filters'**
  String get appLogNoMatches;

  /// No description provided for @appLogFilteredLineCount.
  ///
  /// In en, this message translates to:
  /// **'{visible} of {total} lines'**
  String appLogFilteredLineCount(int visible, int total);

  /// Title shown in iOS continued-task system UI.
  ///
  /// In en, this message translates to:
  /// **'Background task'**
  String get iosContinuedTaskTitle;

  /// No description provided for @mermaidCatalogTypeFlowchart.
  ///
  /// In en, this message translates to:
  /// **'Flowchart'**
  String get mermaidCatalogTypeFlowchart;

  /// No description provided for @mermaidCatalogDescriptionFlowchart.
  ///
  /// In en, this message translates to:
  /// **'Flowchart — show steps, branches, and loops'**
  String get mermaidCatalogDescriptionFlowchart;

  /// No description provided for @mermaidCatalogTypeSequenceDiagram.
  ///
  /// In en, this message translates to:
  /// **'Sequence diagram'**
  String get mermaidCatalogTypeSequenceDiagram;

  /// No description provided for @mermaidCatalogDescriptionSequenceDiagram.
  ///
  /// In en, this message translates to:
  /// **'Sequence diagram — show interactions between participants'**
  String get mermaidCatalogDescriptionSequenceDiagram;

  /// No description provided for @mermaidCatalogTypeClassDiagram.
  ///
  /// In en, this message translates to:
  /// **'Class diagram'**
  String get mermaidCatalogTypeClassDiagram;

  /// No description provided for @mermaidCatalogDescriptionClassDiagram.
  ///
  /// In en, this message translates to:
  /// **'Class diagram — show relationships between class attributes and methods'**
  String get mermaidCatalogDescriptionClassDiagram;

  /// No description provided for @mermaidCatalogTypeStateDiagram.
  ///
  /// In en, this message translates to:
  /// **'State diagram'**
  String get mermaidCatalogTypeStateDiagram;

  /// No description provided for @mermaidCatalogDescriptionStateDiagram.
  ///
  /// In en, this message translates to:
  /// **'State diagram — show state transitions'**
  String get mermaidCatalogDescriptionStateDiagram;

  /// No description provided for @mermaidCatalogTypeErDiagram.
  ///
  /// In en, this message translates to:
  /// **'ER diagram'**
  String get mermaidCatalogTypeErDiagram;

  /// No description provided for @mermaidCatalogDescriptionErDiagram.
  ///
  /// In en, this message translates to:
  /// **'ER diagram — show entity relationships'**
  String get mermaidCatalogDescriptionErDiagram;

  /// No description provided for @mermaidCatalogTypeGantt.
  ///
  /// In en, this message translates to:
  /// **'Gantt chart'**
  String get mermaidCatalogTypeGantt;

  /// No description provided for @mermaidCatalogDescriptionGantt.
  ///
  /// In en, this message translates to:
  /// **'Gantt chart — show a project timeline'**
  String get mermaidCatalogDescriptionGantt;

  /// No description provided for @mermaidCatalogTypePie.
  ///
  /// In en, this message translates to:
  /// **'Pie chart'**
  String get mermaidCatalogTypePie;

  /// No description provided for @mermaidCatalogDescriptionPie.
  ///
  /// In en, this message translates to:
  /// **'Pie chart — show proportional data'**
  String get mermaidCatalogDescriptionPie;

  /// No description provided for @mermaidCatalogTypeJourney.
  ///
  /// In en, this message translates to:
  /// **'User journey'**
  String get mermaidCatalogTypeJourney;

  /// No description provided for @mermaidCatalogDescriptionJourney.
  ///
  /// In en, this message translates to:
  /// **'User journey — show a user experience flow'**
  String get mermaidCatalogDescriptionJourney;

  /// No description provided for @mermaidCatalogTypeGitGraph.
  ///
  /// In en, this message translates to:
  /// **'Git graph'**
  String get mermaidCatalogTypeGitGraph;

  /// No description provided for @mermaidCatalogDescriptionGitGraph.
  ///
  /// In en, this message translates to:
  /// **'Git graph — show branches and commits'**
  String get mermaidCatalogDescriptionGitGraph;

  /// No description provided for @mermaidCatalogTypeMindmap.
  ///
  /// In en, this message translates to:
  /// **'Mind map'**
  String get mermaidCatalogTypeMindmap;

  /// No description provided for @mermaidCatalogDescriptionMindmap.
  ///
  /// In en, this message translates to:
  /// **'Mind map — show a hierarchy'**
  String get mermaidCatalogDescriptionMindmap;

  /// No description provided for @mermaidCatalogTypeTimeline.
  ///
  /// In en, this message translates to:
  /// **'Timeline'**
  String get mermaidCatalogTypeTimeline;

  /// No description provided for @mermaidCatalogDescriptionTimeline.
  ///
  /// In en, this message translates to:
  /// **'Timeline — show events in chronological order'**
  String get mermaidCatalogDescriptionTimeline;

  /// No description provided for @mermaidCatalogTypeBlock.
  ///
  /// In en, this message translates to:
  /// **'Block diagram'**
  String get mermaidCatalogTypeBlock;

  /// No description provided for @mermaidCatalogDescriptionBlock.
  ///
  /// In en, this message translates to:
  /// **'Block diagram — show block layout and relationships'**
  String get mermaidCatalogDescriptionBlock;

  /// No description provided for @mermaidCatalogTypeRequirement.
  ///
  /// In en, this message translates to:
  /// **'Requirement diagram'**
  String get mermaidCatalogTypeRequirement;

  /// No description provided for @mermaidCatalogDescriptionRequirement.
  ///
  /// In en, this message translates to:
  /// **'Requirement diagram — show requirements and implementation relationships'**
  String get mermaidCatalogDescriptionRequirement;

  /// No description provided for @mermaidCatalogTemplateFlowchart.
  ///
  /// In en, this message translates to:
  /// **'graph TD\n  A[Start]\n  B[Process step]\n  C<MERMAID_OPEN_BRACE>Condition<MERMAID_CLOSE_BRACE>\n  D[End]\n\n  A --> B\n  B --> C\n  C -->|Yes| D\n  C -->|No| B'**
  String get mermaidCatalogTemplateFlowchart;

  /// No description provided for @mermaidCatalogTemplateSequenceDiagram.
  ///
  /// In en, this message translates to:
  /// **'sequenceDiagram\n  participant \"User\" as 用户\n  participant \"System\" as 系统\n  participant \"Database\" as 数据库\n\n  用户->>系统: Send request\n  系统->>数据库: Query data\n  数据库-->>系统: Return result\n  系统-->>用户: Show result'**
  String get mermaidCatalogTemplateSequenceDiagram;

  /// No description provided for @mermaidCatalogTemplateClassDiagram.
  ///
  /// In en, this message translates to:
  /// **'classDiagram\n  class Person <MERMAID_OPEN_BRACE>\n    +String name\n    +int age\n    +getName() String\n    +setName(String name) void\n  <MERMAID_CLOSE_BRACE>\n  class Student <MERMAID_OPEN_BRACE>\n    +String studentId\n    +study() void\n  <MERMAID_CLOSE_BRACE>\n  class Teacher <MERMAID_OPEN_BRACE>\n    +String teacherId\n    +teach() void\n  <MERMAID_CLOSE_BRACE>\n  Student --|> Person\n  Teacher --|> Person'**
  String get mermaidCatalogTemplateClassDiagram;

  /// No description provided for @mermaidCatalogTemplateStateDiagram.
  ///
  /// In en, this message translates to:
  /// **'stateDiagram-v2\n  state \"Pending\" as 待处理\n  state \"Processing\" as 处理中\n  state \"Completed\" as 已完成\n  state \"Failed\" as 失败\n  [*] --> 待处理\n  待处理 --> 处理中\n  处理中 --> 已完成\n  处理中 --> 失败\n  失败 --> 待处理\n  已完成 --> [*]'**
  String get mermaidCatalogTemplateStateDiagram;

  /// No description provided for @mermaidCatalogTemplateErDiagram.
  ///
  /// In en, this message translates to:
  /// **'erDiagram\n  CUSTOMER ||--o<MERMAID_OPEN_BRACE> ORDER : places\n  ORDER ||--|<MERMAID_OPEN_BRACE> ORDER_ITEM : contains\n  PRODUCT ||--o<MERMAID_OPEN_BRACE> ORDER_ITEM : includes\n  CUSTOMER <MERMAID_OPEN_BRACE>\n    int id PK\n    string name\n    string email\n  <MERMAID_CLOSE_BRACE>\n  ORDER <MERMAID_OPEN_BRACE>\n    int id PK\n    int customer_id FK\n    date order_date\n  <MERMAID_CLOSE_BRACE>\n  PRODUCT <MERMAID_OPEN_BRACE>\n    int id PK\n    string name\n    float price\n  <MERMAID_CLOSE_BRACE>'**
  String get mermaidCatalogTemplateErDiagram;

  /// No description provided for @mermaidCatalogTemplateGantt.
  ///
  /// In en, this message translates to:
  /// **'gantt\n  title Project Gantt chart\n  dateFormat  YYYY-MM-DD\n  axisFormat  %m/%d\n\n  section Requirements\n  Requirements analysis :a1, 2024-01-01, 14d\n  Prototype design     :a2, after a1, 10d\n\n  section Development\n  Frontend development  :b1, after a2, 20d\n  Backend development  :b2, after a2, 20d\n  API integration      :b3, after b1, 7d\n\n  section Testing\n  Feature testing      :c1, after b3, 10d\n  Deployment           :c2, after c1, 3d'**
  String get mermaidCatalogTemplateGantt;

  /// No description provided for @mermaidCatalogTemplatePie.
  ///
  /// In en, this message translates to:
  /// **'pie showData\n  title Data distribution\n  \"Category A\" : 40\n  \"Category B\" : 25\n  \"Category C\" : 20\n  \"Category D\" : 15'**
  String get mermaidCatalogTemplatePie;

  /// No description provided for @mermaidCatalogTemplateJourney.
  ///
  /// In en, this message translates to:
  /// **'journey\n  title User registration\n  section Sign-up\n    Open sign-up page: 5: User\n    Enter information: 3: User\n    Submit request: 4: User\n  section Verification\n    Receive code: 3: System\n    Enter code: 4: User\n    Verification succeeds: 5: System, User'**
  String get mermaidCatalogTemplateJourney;

  /// No description provided for @mermaidCatalogTemplateGitGraph.
  ///
  /// In en, this message translates to:
  /// **'gitGraph\n  commit id: \"初始提交\"\n  commit id: \"添加功能A\"\n  branch develop\n  checkout develop\n  commit id: \"开发新功能\"\n  commit id: \"修复bug\"\n  checkout main\n  merge develop\n  commit id: \"发布v1.0\"'**
  String get mermaidCatalogTemplateGitGraph;

  /// No description provided for @mermaidCatalogTemplateMindmap.
  ///
  /// In en, this message translates to:
  /// **'mindmap\n  root((Project management))\n    Requirements\n      Functional\n      Non-functional\n    Development\n      Frontend\n      Backend\n    Testing\n      Unit tests\n      Integration tests\n    Deployment\n      Test environment\n      Production environment'**
  String get mermaidCatalogTemplateMindmap;

  /// No description provided for @mermaidCatalogTemplateTimeline.
  ///
  /// In en, this message translates to:
  /// **'timeline\n  title Project milestones\n  2024-Q1 : Requirements research : Plan confirmed\n  2024-Q2 : Development : Features implemented\n  2024-Q3 : Testing : Bug fixes : Performance tuning\n  2024-Q4 : Deployment : Operations and maintenance'**
  String get mermaidCatalogTemplateTimeline;

  /// No description provided for @mermaidCatalogTemplateBlock.
  ///
  /// In en, this message translates to:
  /// **'block-beta\n  columns 3\n  A[\"Requirements\"] B[\"Development\"] C[\"Testing\"]\n  D[\"Deployment\"] E[\"Operations\"] F[\"Monitoring\"]\n  A --> B\n  B --> C\n  C --> D\n  D --> E\n  E --> F'**
  String get mermaidCatalogTemplateBlock;

  /// No description provided for @mermaidCatalogTemplateRequirement.
  ///
  /// In en, this message translates to:
  /// **'requirementDiagram\n  requirement 用户登录 <MERMAID_OPEN_BRACE>\n    id: 1\n    text: A user can sign in with an account and password\n    risk: medium\n    verifyMethod: test\n  <MERMAID_CLOSE_BRACE>\n  element 登录页面 <MERMAID_OPEN_BRACE>\n    type: UI\n  <MERMAID_CLOSE_BRACE>\n  element 认证服务 <MERMAID_OPEN_BRACE>\n    type: Service\n  <MERMAID_CLOSE_BRACE>\n  登录页面 - satisfies -> 用户登录\n  认证服务 - verifies -> 用户登录'**
  String get mermaidCatalogTemplateRequirement;

  /// No description provided for @mermaidCatalogDefaultFileName.
  ///
  /// In en, this message translates to:
  /// **'My chart'**
  String get mermaidCatalogDefaultFileName;

  /// No description provided for @mermaidCatalogActionAddNode.
  ///
  /// In en, this message translates to:
  /// **'Add node'**
  String get mermaidCatalogActionAddNode;

  /// No description provided for @mermaidCatalogActionAddDecision.
  ///
  /// In en, this message translates to:
  /// **'Add decision'**
  String get mermaidCatalogActionAddDecision;

  /// No description provided for @mermaidCatalogActionAddEdge.
  ///
  /// In en, this message translates to:
  /// **'Add edge'**
  String get mermaidCatalogActionAddEdge;

  /// No description provided for @mermaidCatalogActionAddSubgraph.
  ///
  /// In en, this message translates to:
  /// **'Add subgraph'**
  String get mermaidCatalogActionAddSubgraph;

  /// No description provided for @mermaidCatalogActionAddParticipant.
  ///
  /// In en, this message translates to:
  /// **'Add participant'**
  String get mermaidCatalogActionAddParticipant;

  /// No description provided for @mermaidCatalogActionAddRequest.
  ///
  /// In en, this message translates to:
  /// **'Add request'**
  String get mermaidCatalogActionAddRequest;

  /// No description provided for @mermaidCatalogActionAddResponse.
  ///
  /// In en, this message translates to:
  /// **'Add response'**
  String get mermaidCatalogActionAddResponse;

  /// No description provided for @mermaidCatalogActionAddNote.
  ///
  /// In en, this message translates to:
  /// **'Add note'**
  String get mermaidCatalogActionAddNote;

  /// No description provided for @mermaidCatalogActionAddClass.
  ///
  /// In en, this message translates to:
  /// **'Add class'**
  String get mermaidCatalogActionAddClass;

  /// No description provided for @mermaidCatalogActionAddInheritance.
  ///
  /// In en, this message translates to:
  /// **'Add inheritance'**
  String get mermaidCatalogActionAddInheritance;

  /// No description provided for @mermaidCatalogActionAddRelationship.
  ///
  /// In en, this message translates to:
  /// **'Add relationship'**
  String get mermaidCatalogActionAddRelationship;

  /// No description provided for @mermaidCatalogActionAddAggregation.
  ///
  /// In en, this message translates to:
  /// **'Add aggregation'**
  String get mermaidCatalogActionAddAggregation;

  /// No description provided for @mermaidCatalogActionAddState.
  ///
  /// In en, this message translates to:
  /// **'Add state'**
  String get mermaidCatalogActionAddState;

  /// No description provided for @mermaidCatalogActionAddTransition.
  ///
  /// In en, this message translates to:
  /// **'Add transition'**
  String get mermaidCatalogActionAddTransition;

  /// No description provided for @mermaidCatalogActionAddStart.
  ///
  /// In en, this message translates to:
  /// **'Add start'**
  String get mermaidCatalogActionAddStart;

  /// No description provided for @mermaidCatalogActionAddEnd.
  ///
  /// In en, this message translates to:
  /// **'Add end'**
  String get mermaidCatalogActionAddEnd;

  /// No description provided for @mermaidCatalogActionAddEntity.
  ///
  /// In en, this message translates to:
  /// **'Add entity'**
  String get mermaidCatalogActionAddEntity;

  /// No description provided for @mermaidCatalogActionAddOneToMany.
  ///
  /// In en, this message translates to:
  /// **'Add one-to-many'**
  String get mermaidCatalogActionAddOneToMany;

  /// No description provided for @mermaidCatalogActionAddManyToMany.
  ///
  /// In en, this message translates to:
  /// **'Add many-to-many'**
  String get mermaidCatalogActionAddManyToMany;

  /// No description provided for @mermaidCatalogActionAddOneToOne.
  ///
  /// In en, this message translates to:
  /// **'Add one-to-one'**
  String get mermaidCatalogActionAddOneToOne;

  /// No description provided for @mermaidCatalogActionAddPhase.
  ///
  /// In en, this message translates to:
  /// **'Add phase'**
  String get mermaidCatalogActionAddPhase;

  /// No description provided for @mermaidCatalogActionAddTask.
  ///
  /// In en, this message translates to:
  /// **'Add task'**
  String get mermaidCatalogActionAddTask;

  /// No description provided for @mermaidCatalogActionAddDependentTask.
  ///
  /// In en, this message translates to:
  /// **'Add dependent task'**
  String get mermaidCatalogActionAddDependentTask;

  /// No description provided for @mermaidCatalogActionAddMilestone.
  ///
  /// In en, this message translates to:
  /// **'Add milestone'**
  String get mermaidCatalogActionAddMilestone;

  /// No description provided for @mermaidCatalogActionAddCategory.
  ///
  /// In en, this message translates to:
  /// **'Add category'**
  String get mermaidCatalogActionAddCategory;

  /// No description provided for @mermaidCatalogActionAddTitle.
  ///
  /// In en, this message translates to:
  /// **'Add title'**
  String get mermaidCatalogActionAddTitle;

  /// No description provided for @mermaidCatalogActionAddSystemTask.
  ///
  /// In en, this message translates to:
  /// **'Add system task'**
  String get mermaidCatalogActionAddSystemTask;

  /// No description provided for @mermaidCatalogActionAddMultiPersonTask.
  ///
  /// In en, this message translates to:
  /// **'Add multi-person task'**
  String get mermaidCatalogActionAddMultiPersonTask;

  /// No description provided for @mermaidCatalogActionAddCommit.
  ///
  /// In en, this message translates to:
  /// **'Add commit'**
  String get mermaidCatalogActionAddCommit;

  /// No description provided for @mermaidCatalogActionCreateBranch.
  ///
  /// In en, this message translates to:
  /// **'Create branch'**
  String get mermaidCatalogActionCreateBranch;

  /// No description provided for @mermaidCatalogActionSwitchBranch.
  ///
  /// In en, this message translates to:
  /// **'Switch branch'**
  String get mermaidCatalogActionSwitchBranch;

  /// No description provided for @mermaidCatalogActionMergeBranch.
  ///
  /// In en, this message translates to:
  /// **'Merge branch'**
  String get mermaidCatalogActionMergeBranch;

  /// No description provided for @mermaidCatalogActionAddBranch.
  ///
  /// In en, this message translates to:
  /// **'Add branch'**
  String get mermaidCatalogActionAddBranch;

  /// No description provided for @mermaidCatalogActionAddChildBranch.
  ///
  /// In en, this message translates to:
  /// **'Add child branch'**
  String get mermaidCatalogActionAddChildBranch;

  /// No description provided for @mermaidCatalogActionAddTopic.
  ///
  /// In en, this message translates to:
  /// **'Add topic'**
  String get mermaidCatalogActionAddTopic;

  /// No description provided for @mermaidCatalogActionAddPeriod.
  ///
  /// In en, this message translates to:
  /// **'Add period'**
  String get mermaidCatalogActionAddPeriod;

  /// No description provided for @mermaidCatalogActionAddBlock.
  ///
  /// In en, this message translates to:
  /// **'Add block'**
  String get mermaidCatalogActionAddBlock;

  /// No description provided for @mermaidCatalogActionAddColumns.
  ///
  /// In en, this message translates to:
  /// **'Add columns'**
  String get mermaidCatalogActionAddColumns;

  /// No description provided for @mermaidCatalogActionAddConnection.
  ///
  /// In en, this message translates to:
  /// **'Add connection'**
  String get mermaidCatalogActionAddConnection;

  /// No description provided for @mermaidCatalogActionAddChildBlock.
  ///
  /// In en, this message translates to:
  /// **'Add child block'**
  String get mermaidCatalogActionAddChildBlock;

  /// No description provided for @mermaidCatalogActionAddRequirement.
  ///
  /// In en, this message translates to:
  /// **'Add requirement'**
  String get mermaidCatalogActionAddRequirement;

  /// No description provided for @mermaidCatalogActionAddElement.
  ///
  /// In en, this message translates to:
  /// **'Add element'**
  String get mermaidCatalogActionAddElement;

  /// No description provided for @mermaidCatalogActionAddVerification.
  ///
  /// In en, this message translates to:
  /// **'Add verification'**
  String get mermaidCatalogActionAddVerification;

  /// No description provided for @mermaidCatalogGanttDependencyBaseTask.
  ///
  /// In en, this message translates to:
  /// **'Dependency base task'**
  String get mermaidCatalogGanttDependencyBaseTask;

  /// No description provided for @mermaidCatalogGanttDependentTaskName.
  ///
  /// In en, this message translates to:
  /// **'Follow-up task'**
  String get mermaidCatalogGanttDependentTaskName;

  /// No description provided for @startupMigrationTitle.
  ///
  /// In en, this message translates to:
  /// **'Data format upgrade complete'**
  String get startupMigrationTitle;

  /// No description provided for @startupMigrationBody.
  ///
  /// In en, this message translates to:
  /// **'Your data has been migrated to the new format. Restart the app to use the updated version.'**
  String get startupMigrationBody;

  /// No description provided for @startupMigrationExit.
  ///
  /// In en, this message translates to:
  /// **'Exit app'**
  String get startupMigrationExit;

  /// No description provided for @startupMigrationRestart.
  ///
  /// In en, this message translates to:
  /// **'Restart now'**
  String get startupMigrationRestart;

  /// No description provided for @startupRecoveryTitle.
  ///
  /// In en, this message translates to:
  /// **'App startup error'**
  String get startupRecoveryTitle;

  /// No description provided for @startupRecoveryFallbackMessage.
  ///
  /// In en, this message translates to:
  /// **'A data format issue was encountered during startup and repaired automatically. Please try again.'**
  String get startupRecoveryFallbackMessage;

  /// No description provided for @startupRecoveryRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get startupRecoveryRetry;

  /// No description provided for @asrFailureDiagnosticFormat.
  ///
  /// In en, this message translates to:
  /// **'ASR {category} at {stage}{chunk}: {message}'**
  String asrFailureDiagnosticFormat(
    Object category,
    Object stage,
    Object chunk,
    Object message,
  );

  /// No description provided for @asrFailureChunkPosition.
  ///
  /// In en, this message translates to:
  /// **', chunk {index}/{count}'**
  String asrFailureChunkPosition(Object index, Object count);

  /// No description provided for @asrFailureRequestFailed.
  ///
  /// In en, this message translates to:
  /// **'Request failed: {detail}'**
  String asrFailureRequestFailed(Object detail);

  /// No description provided for @asrChunkAllFailed.
  ///
  /// In en, this message translates to:
  /// **'Chunked transcription failed ({count} chunks, none succeeded)'**
  String asrChunkAllFailed(Object count);

  /// No description provided for @asrChunkIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Chunked transcription is incomplete ({succeeded}/{count} chunks succeeded)'**
  String asrChunkIncomplete(Object succeeded, Object count);

  /// No description provided for @asrChunkSucceeded.
  ///
  /// In en, this message translates to:
  /// **'Succeeded: {detail}'**
  String asrChunkSucceeded(Object detail);

  /// No description provided for @asrChunkFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed: {detail}'**
  String asrChunkFailed(Object detail);

  /// No description provided for @asrChunkUncertain.
  ///
  /// In en, this message translates to:
  /// **'Outcome uncertain: {detail}'**
  String asrChunkUncertain(Object detail);

  /// No description provided for @asrChunkDetails.
  ///
  /// In en, this message translates to:
  /// **'Chunk {index} ({start}–{end}s) {status}'**
  String asrChunkDetails(Object index, Object start, Object end, Object status);

  /// No description provided for @asrChunkCheckpointFailure.
  ///
  /// In en, this message translates to:
  /// **'Saving chunk status failed: {detail}'**
  String asrChunkCheckpointFailure(Object detail);

  /// No description provided for @asrChunkUncertainGuidance.
  ///
  /// In en, this message translates to:
  /// **'Request outcome is uncertain. Retrying has stopped to avoid duplicate submissions. Select the audio again to create a new task.'**
  String get asrChunkUncertainGuidance;

  /// No description provided for @asrRetryAudioLost.
  ///
  /// In en, this message translates to:
  /// **'The original audio file was lost. Select the audio again to retry: {audioName}'**
  String asrRetryAudioLost(Object audioName);

  /// No description provided for @asrRetryAudioCorrupt.
  ///
  /// In en, this message translates to:
  /// **'The original audio file is corrupted. Select the audio again to retry: {audioName}'**
  String asrRetryAudioCorrupt(Object audioName);

  /// No description provided for @asrFailureChunkIndex.
  ///
  /// In en, this message translates to:
  /// **', chunk {index}'**
  String asrFailureChunkIndex(Object index);

  /// No description provided for @asrChunkDetailsSeparator.
  ///
  /// In en, this message translates to:
  /// **'; '**
  String get asrChunkDetailsSeparator;

  /// No description provided for @asrRecognitionFailed.
  ///
  /// In en, this message translates to:
  /// **'ASR recognition failed: {detail}'**
  String asrRecognitionFailed(Object detail);

  /// No description provided for @asrFailureCategoryAuthentication.
  ///
  /// In en, this message translates to:
  /// **'authentication'**
  String get asrFailureCategoryAuthentication;

  /// No description provided for @asrFailureCategoryRateLimit.
  ///
  /// In en, this message translates to:
  /// **'rate limit'**
  String get asrFailureCategoryRateLimit;

  /// No description provided for @asrFailureCategorySizeLimit.
  ///
  /// In en, this message translates to:
  /// **'size limit'**
  String get asrFailureCategorySizeLimit;

  /// No description provided for @asrFailureCategoryNetwork.
  ///
  /// In en, this message translates to:
  /// **'network'**
  String get asrFailureCategoryNetwork;

  /// No description provided for @asrFailureCategoryResponseParsing.
  ///
  /// In en, this message translates to:
  /// **'response parsing'**
  String get asrFailureCategoryResponseParsing;

  /// No description provided for @asrFailureCategoryLocalProcessing.
  ///
  /// In en, this message translates to:
  /// **'local processing'**
  String get asrFailureCategoryLocalProcessing;

  /// No description provided for @asrFailureCategoryProvider.
  ///
  /// In en, this message translates to:
  /// **'provider'**
  String get asrFailureCategoryProvider;

  /// No description provided for @asrFailureCategoryUnknown.
  ///
  /// In en, this message translates to:
  /// **'unknown'**
  String get asrFailureCategoryUnknown;

  /// No description provided for @asrFailureStagePreprocessing.
  ///
  /// In en, this message translates to:
  /// **'preprocessing'**
  String get asrFailureStagePreprocessing;

  /// No description provided for @asrFailureStageEncoding.
  ///
  /// In en, this message translates to:
  /// **'encoding'**
  String get asrFailureStageEncoding;

  /// No description provided for @asrFailureStageValidation.
  ///
  /// In en, this message translates to:
  /// **'validation'**
  String get asrFailureStageValidation;

  /// No description provided for @asrFailureStageRequest.
  ///
  /// In en, this message translates to:
  /// **'request'**
  String get asrFailureStageRequest;

  /// No description provided for @asrFailureStageUploading.
  ///
  /// In en, this message translates to:
  /// **'uploading'**
  String get asrFailureStageUploading;

  /// No description provided for @asrFailureStageWaiting.
  ///
  /// In en, this message translates to:
  /// **'waiting'**
  String get asrFailureStageWaiting;

  /// No description provided for @asrFailureStageReceiving.
  ///
  /// In en, this message translates to:
  /// **'receiving'**
  String get asrFailureStageReceiving;

  /// No description provided for @asrFailureStageResponse.
  ///
  /// In en, this message translates to:
  /// **'response'**
  String get asrFailureStageResponse;

  /// No description provided for @asrFailureStageParsing.
  ///
  /// In en, this message translates to:
  /// **'parsing'**
  String get asrFailureStageParsing;

  /// No description provided for @asrFailureStageStorage.
  ///
  /// In en, this message translates to:
  /// **'storage'**
  String get asrFailureStageStorage;

  /// No description provided for @chatMissingProvider.
  ///
  /// In en, this message translates to:
  /// **'Please configure a chat provider first'**
  String get chatMissingProvider;

  /// No description provided for @anthropicStreamApiError.
  ///
  /// In en, this message translates to:
  /// **'Anthropic API error: {detail}'**
  String anthropicStreamApiError(Object detail);

  /// No description provided for @anthropicStreamUnknownError.
  ///
  /// In en, this message translates to:
  /// **'Unknown error'**
  String get anthropicStreamUnknownError;

  /// No description provided for @chatHttpRequestFailed.
  ///
  /// In en, this message translates to:
  /// **'API request failed (HTTP {statusCode}): {detail}'**
  String chatHttpRequestFailed(Object statusCode, Object detail);

  /// No description provided for @fileUploadApiKeyMissing.
  ///
  /// In en, this message translates to:
  /// **'API key is not configured; file upload is unavailable'**
  String get fileUploadApiKeyMissing;

  /// No description provided for @fileUploadApiUrlMissing.
  ///
  /// In en, this message translates to:
  /// **'API URL is not configured; file upload is unavailable'**
  String get fileUploadApiUrlMissing;

  /// No description provided for @fileUploadContentEmpty.
  ///
  /// In en, this message translates to:
  /// **'File content is empty'**
  String get fileUploadContentEmpty;

  /// No description provided for @fileUploadFilenameEmpty.
  ///
  /// In en, this message translates to:
  /// **'File name is empty'**
  String get fileUploadFilenameEmpty;

  /// No description provided for @fileUploadMimeTypeEmpty.
  ///
  /// In en, this message translates to:
  /// **'MIME type is empty'**
  String get fileUploadMimeTypeEmpty;

  /// No description provided for @fileUploadPurposeEmpty.
  ///
  /// In en, this message translates to:
  /// **'Upload purpose is empty'**
  String get fileUploadPurposeEmpty;

  /// No description provided for @fileUploadCanceled.
  ///
  /// In en, this message translates to:
  /// **'File upload was canceled'**
  String get fileUploadCanceled;

  /// No description provided for @fileUploadCreateMissingId.
  ///
  /// In en, this message translates to:
  /// **'Upload creation failed: response is missing upload id'**
  String get fileUploadCreateMissingId;

  /// No description provided for @fileUploadPartMissingId.
  ///
  /// In en, this message translates to:
  /// **'Part upload failed: response is missing part id'**
  String get fileUploadPartMissingId;

  /// No description provided for @fileUploadCompleteMissingFile.
  ///
  /// In en, this message translates to:
  /// **'Upload completion failed: response is missing file object'**
  String get fileUploadCompleteMissingFile;

  /// No description provided for @fileUploadMissingFileId.
  ///
  /// In en, this message translates to:
  /// **'File upload failed: response is missing file id'**
  String get fileUploadMissingFileId;

  /// No description provided for @fileUploadRequestFailedStatus.
  ///
  /// In en, this message translates to:
  /// **'File upload request failed (HTTP {statusCode}): {detail}'**
  String fileUploadRequestFailedStatus(Object statusCode, Object detail);

  /// No description provided for @fileUploadRequestFailed.
  ///
  /// In en, this message translates to:
  /// **'File upload request failed: {detail}'**
  String fileUploadRequestFailed(Object detail);

  /// No description provided for @chatApiKeyNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'API key is not configured'**
  String get chatApiKeyNotConfigured;

  /// No description provided for @chatStreamError.
  ///
  /// In en, this message translates to:
  /// **'API stream error: {detail}'**
  String chatStreamError(Object detail);

  /// No description provided for @chatChoicesMissing.
  ///
  /// In en, this message translates to:
  /// **'API response has no choices'**
  String get chatChoicesMissing;

  /// No description provided for @chatContentBlocksMissing.
  ///
  /// In en, this message translates to:
  /// **'API response has no content blocks'**
  String get chatContentBlocksMissing;

  /// No description provided for @chatResponseContentEmpty.
  ///
  /// In en, this message translates to:
  /// **'API response content is empty'**
  String get chatResponseContentEmpty;

  /// No description provided for @chatRequestFailed.
  ///
  /// In en, this message translates to:
  /// **'Request failed: {detail}'**
  String chatRequestFailed(Object detail);

  /// No description provided for @startupTagline.
  ///
  /// In en, this message translates to:
  /// **'Your learning assistant'**
  String get startupTagline;

  /// No description provided for @startupProgressDataSafety.
  ///
  /// In en, this message translates to:
  /// **'Checking data safety...'**
  String get startupProgressDataSafety;

  /// No description provided for @startupProgressFormatVersion.
  ///
  /// In en, this message translates to:
  /// **'Checking data format version...'**
  String get startupProgressFormatVersion;

  /// No description provided for @startupProgressDataFormat.
  ///
  /// In en, this message translates to:
  /// **'Validating data formats...'**
  String get startupProgressDataFormat;

  /// No description provided for @startupProgressDataIntegrity.
  ///
  /// In en, this message translates to:
  /// **'Checking data integrity...'**
  String get startupProgressDataIntegrity;

  /// No description provided for @startupProgressResults.
  ///
  /// In en, this message translates to:
  /// **'Processing check results...'**
  String get startupProgressResults;

  /// No description provided for @startupProgressCompleteWithWarnings.
  ///
  /// In en, this message translates to:
  /// **'Startup complete (note: {warning})'**
  String startupProgressCompleteWithWarnings(Object warning);

  /// No description provided for @startupProgressCompleteAfterMigration.
  ///
  /// In en, this message translates to:
  /// **'Data checks complete. Preparing to start the app.'**
  String get startupProgressCompleteAfterMigration;

  /// No description provided for @startupProgressReady.
  ///
  /// In en, this message translates to:
  /// **'Preparing to start the app.'**
  String get startupProgressReady;

  /// No description provided for @startupWarningErrorCount.
  ///
  /// In en, this message translates to:
  /// **'Found {count} data issue(s):'**
  String startupWarningErrorCount(Object count);

  /// No description provided for @startupWarningWarningCount.
  ///
  /// In en, this message translates to:
  /// **'{count} warning(s):'**
  String startupWarningWarningCount(Object count);

  /// No description provided for @startupIssueProviderEntriesInvalid.
  ///
  /// In en, this message translates to:
  /// **'Provider entries have an invalid format: expected a JSON array.'**
  String get startupIssueProviderEntriesInvalid;

  /// No description provided for @startupIssueProviderEntryInvalid.
  ///
  /// In en, this message translates to:
  /// **'Provider entry {index} is null or has an invalid type.'**
  String startupIssueProviderEntryInvalid(Object index);

  /// No description provided for @startupIssueProviderIdMissing.
  ///
  /// In en, this message translates to:
  /// **'Provider entry {index} is missing an ID or has an empty ID.'**
  String startupIssueProviderIdMissing(Object index);

  /// No description provided for @startupIssueProviderTypeMissing.
  ///
  /// In en, this message translates to:
  /// **'Provider entry {index} is missing a type or has an empty type.'**
  String startupIssueProviderTypeMissing(Object index);

  /// No description provided for @startupIssueProviderNameMissing.
  ///
  /// In en, this message translates to:
  /// **'Provider entry {index} is missing a name or has an empty name.'**
  String startupIssueProviderNameMissing(Object index);

  /// No description provided for @startupIssueProviderListInvalid.
  ///
  /// In en, this message translates to:
  /// **'Provider entry {index} field {field} is not a valid list.'**
  String startupIssueProviderListInvalid(Object index, Object field);

  /// No description provided for @startupIssueProviderNestedItemInvalid.
  ///
  /// In en, this message translates to:
  /// **'Provider entry {index}, {field} contains an invalid item that may cause a parsing failure.'**
  String startupIssueProviderNestedItemInvalid(Object index, Object field);

  /// No description provided for @startupIssueConversationsInvalid.
  ///
  /// In en, this message translates to:
  /// **'Conversations have an invalid format: expected a JSON array.'**
  String get startupIssueConversationsInvalid;

  /// No description provided for @startupIssueConversationInvalid.
  ///
  /// In en, this message translates to:
  /// **'Conversation {index} is null or has an invalid type.'**
  String startupIssueConversationInvalid(Object index);

  /// No description provided for @startupIssueConversationIdMissing.
  ///
  /// In en, this message translates to:
  /// **'Conversation {index} is missing an ID.'**
  String startupIssueConversationIdMissing(Object index);

  /// No description provided for @startupIssueConversationMessagesMissing.
  ///
  /// In en, this message translates to:
  /// **'Conversation {index} is missing its messages field.'**
  String startupIssueConversationMessagesMissing(Object index);

  /// No description provided for @startupIssueConversationMessagesInvalid.
  ///
  /// In en, this message translates to:
  /// **'Conversation {index} messages field is not a valid list.'**
  String startupIssueConversationMessagesInvalid(Object index);

  /// No description provided for @startupIssueUnknownProviderType.
  ///
  /// In en, this message translates to:
  /// **'Provider entry {index} uses unknown provider type \"{type}\" and may not work correctly.'**
  String startupIssueUnknownProviderType(Object index, Object type);

  /// No description provided for @startupErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'App startup failed'**
  String get startupErrorTitle;

  /// No description provided for @startupErrorDetails.
  ///
  /// In en, this message translates to:
  /// **'Error: {error}'**
  String startupErrorDetails(Object error);

  /// No description provided for @renderErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Interface rendering error'**
  String get renderErrorTitle;

  /// No description provided for @renderErrorDebugTitle.
  ///
  /// In en, this message translates to:
  /// **'Interface rendering error (Debug mode)'**
  String get renderErrorDebugTitle;

  /// No description provided for @renderErrorRestartMessage.
  ///
  /// In en, this message translates to:
  /// **'Please try restarting the app.'**
  String get renderErrorRestartMessage;

  /// No description provided for @batchDlgFileName.
  ///
  /// In en, this message translates to:
  /// **'File name'**
  String get batchDlgFileName;

  /// No description provided for @batchDlgFolderName.
  ///
  /// In en, this message translates to:
  /// **'Folder name'**
  String get batchDlgFolderName;

  /// No description provided for @batchDlgFileNameConflict.
  ///
  /// In en, this message translates to:
  /// **'Another file in this folder has the same name'**
  String get batchDlgFileNameConflict;

  /// No description provided for @batchDlgFolderNameConflict.
  ///
  /// In en, this message translates to:
  /// **'A folder with the same name already exists at the target location'**
  String get batchDlgFolderNameConflict;

  /// No description provided for @batchDlgFolderNameSwapConflict.
  ///
  /// In en, this message translates to:
  /// **'Folder names cannot be exchanged in the same batch'**
  String get batchDlgFolderNameSwapConflict;

  /// No description provided for @batchDlgControlCharacterError.
  ///
  /// In en, this message translates to:
  /// **'Name cannot contain control characters'**
  String get batchDlgControlCharacterError;

  /// No description provided for @batchDlgNameWhitespaceError.
  ///
  /// In en, this message translates to:
  /// **'Name cannot begin or end with whitespace; use the whitespace cleanup rule'**
  String get batchDlgNameWhitespaceError;

  /// No description provided for @batchDlgNameEmpty.
  ///
  /// In en, this message translates to:
  /// **'{kind} cannot be empty'**
  String batchDlgNameEmpty(String kind);

  /// No description provided for @batchDlgNameTrailingWhitespace.
  ///
  /// In en, this message translates to:
  /// **'{kind} cannot end with whitespace'**
  String batchDlgNameTrailingWhitespace(String kind);

  /// No description provided for @batchDlgNameTooLong.
  ///
  /// In en, this message translates to:
  /// **'{kind} cannot exceed {count} characters'**
  String batchDlgNameTooLong(String kind, String count);

  /// No description provided for @batchDlgNameIllegalCharacters.
  ///
  /// In en, this message translates to:
  /// **'{kind} cannot contain Windows-invalid characters'**
  String batchDlgNameIllegalCharacters(String kind);

  /// No description provided for @batchDlgNameTrailingDot.
  ///
  /// In en, this message translates to:
  /// **'{kind} cannot end with a period'**
  String batchDlgNameTrailingDot(String kind);

  /// No description provided for @batchDlgNameReserved.
  ///
  /// In en, this message translates to:
  /// **'{kind} cannot use a reserved Windows name'**
  String batchDlgNameReserved(String kind);

  /// No description provided for @batchDlgIntermediateNameTooLong.
  ///
  /// In en, this message translates to:
  /// **'An intermediate name is too long; adjust the rules'**
  String get batchDlgIntermediateNameTooLong;

  /// No description provided for @batchDlgTemplateMissingDate.
  ///
  /// In en, this message translates to:
  /// **'This item has no {date} date; adjust the template'**
  String batchDlgTemplateMissingDate(String date);

  /// No description provided for @batchDlgCreatedDate.
  ///
  /// In en, this message translates to:
  /// **'creation'**
  String get batchDlgCreatedDate;

  /// No description provided for @batchDlgModifiedDate.
  ///
  /// In en, this message translates to:
  /// **'modification'**
  String get batchDlgModifiedDate;

  /// No description provided for @connectivityTestHttpSuccess.
  ///
  /// In en, this message translates to:
  /// **'HTTP tool request succeeded'**
  String get connectivityTestHttpSuccess;

  /// No description provided for @connectivityTestHttpFailure.
  ///
  /// In en, this message translates to:
  /// **'HTTP tool request failed'**
  String get connectivityTestHttpFailure;

  /// No description provided for @connectivityTestInvalidMcpConfig.
  ///
  /// In en, this message translates to:
  /// **'Invalid MCP configuration'**
  String get connectivityTestInvalidMcpConfig;

  /// No description provided for @connectivityTestMissingTransport.
  ///
  /// In en, this message translates to:
  /// **'A valid transport type configuration is missing.'**
  String get connectivityTestMissingTransport;

  /// No description provided for @connectivityTestStdioUnsupported.
  ///
  /// In en, this message translates to:
  /// **'stdio is not supported on this platform'**
  String get connectivityTestStdioUnsupported;

  /// No description provided for @connectivityTestStdioDesktopOnly.
  ///
  /// In en, this message translates to:
  /// **'stdio MCP requires starting a local process. Test it in the Stroom desktop app.'**
  String get connectivityTestStdioDesktopOnly;

  /// No description provided for @connectivityTestInvalidContent.
  ///
  /// In en, this message translates to:
  /// **'Invalid test content'**
  String get connectivityTestInvalidContent;

  /// No description provided for @connectivityTestMethodMustBeString.
  ///
  /// In en, this message translates to:
  /// **'method must be a string.'**
  String get connectivityTestMethodMustBeString;

  /// No description provided for @connectivityTestUnsupportedMethod.
  ///
  /// In en, this message translates to:
  /// **'Unsupported test method'**
  String get connectivityTestUnsupportedMethod;

  /// No description provided for @connectivityTestReadOnlyMethodOnly.
  ///
  /// In en, this message translates to:
  /// **'To avoid writing remote business data, MCP connectivity tests only allow the read-only tools/list method.'**
  String get connectivityTestReadOnlyMethodOnly;

  /// No description provided for @connectivityTestParamsMustBeObject.
  ///
  /// In en, this message translates to:
  /// **'params must be a JSON object.'**
  String get connectivityTestParamsMustBeObject;

  /// No description provided for @connectivityTestMcpConnectionFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not connect to the MCP service'**
  String get connectivityTestMcpConnectionFailed;

  /// No description provided for @connectivityTestCheckConnectionSettings.
  ///
  /// In en, this message translates to:
  /// **'Check the address, authentication, and network, or view the app log for connection details.'**
  String get connectivityTestCheckConnectionSettings;

  /// No description provided for @connectivityTestRemainingToolsOmitted.
  ///
  /// In en, this message translates to:
  /// **'; remaining tools omitted'**
  String get connectivityTestRemainingToolsOmitted;

  /// No description provided for @connectivityTestMcpSuccess.
  ///
  /// In en, this message translates to:
  /// **'MCP connectivity test succeeded'**
  String get connectivityTestMcpSuccess;

  /// No description provided for @connectivityTestToolNames.
  ///
  /// In en, this message translates to:
  /// **': {names}'**
  String connectivityTestToolNames(Object names);

  /// No description provided for @connectivityTestMcpSuccessDetails.
  ///
  /// In en, this message translates to:
  /// **'Connection and tools/list request succeeded; found {count} tools{names}{suffix}.'**
  String connectivityTestMcpSuccessDetails(
    int count,
    String names,
    String suffix,
  );

  /// No description provided for @connectivityTestTodoMutationBlocked.
  ///
  /// In en, this message translates to:
  /// **'Test parameters would modify todo data'**
  String get connectivityTestTodoMutationBlocked;

  /// No description provided for @connectivityTestTodoReadOnly.
  ///
  /// In en, this message translates to:
  /// **'To protect the current session todo list, omit todos or set it to null in connectivity tests.'**
  String get connectivityTestTodoReadOnly;

  /// No description provided for @connectivityTestUnknownBuiltin.
  ///
  /// In en, this message translates to:
  /// **'Unknown built-in tool'**
  String get connectivityTestUnknownBuiltin;

  /// No description provided for @connectivityTestBuiltinExecutorMissing.
  ///
  /// In en, this message translates to:
  /// **'No test executor found for tool \"{toolName}\".'**
  String connectivityTestBuiltinExecutorMissing(String toolName);

  /// No description provided for @connectivityTestBuiltinSuccess.
  ///
  /// In en, this message translates to:
  /// **'Built-in tool test succeeded'**
  String get connectivityTestBuiltinSuccess;

  /// No description provided for @connectivityTestBuiltinFailure.
  ///
  /// In en, this message translates to:
  /// **'Built-in tool test failed'**
  String get connectivityTestBuiltinFailure;

  /// No description provided for @connectivityTestTopLevelObjectRequired.
  ///
  /// In en, this message translates to:
  /// **'Test content must be a top-level JSON object.'**
  String get connectivityTestTopLevelObjectRequired;

  /// No description provided for @connectivityTestRequestTimeout.
  ///
  /// In en, this message translates to:
  /// **'Request timed out. Check the service response and network.'**
  String get connectivityTestRequestTimeout;

  /// No description provided for @connectivityTestMcpRequestTimeout.
  ///
  /// In en, this message translates to:
  /// **'MCP request timed out: {method}'**
  String connectivityTestMcpRequestTimeout(String method);

  /// No description provided for @connectivityTestResultTruncated.
  ///
  /// In en, this message translates to:
  /// **'… (result truncated)'**
  String get connectivityTestResultTruncated;

  /// No description provided for @toolResultWebSearchEmptyQuery.
  ///
  /// In en, this message translates to:
  /// **'Error: The search query cannot be empty.'**
  String get toolResultWebSearchEmptyQuery;

  /// No description provided for @toolResultWebSearchInvalidSource.
  ///
  /// In en, this message translates to:
  /// **'Error: Unsupported search engine \"{source}\". Supported values: google, bing, baidu.'**
  String toolResultWebSearchInvalidSource(Object source);

  /// No description provided for @toolResultWebSearchFallback.
  ///
  /// In en, this message translates to:
  /// **'The preferred engine {preferred} {reason}; switched to {fallback}.'**
  String toolResultWebSearchFallback(
    Object preferred,
    Object reason,
    Object fallback,
  );

  /// No description provided for @toolResultWebSearchNotFound.
  ///
  /// In en, this message translates to:
  /// **'No relevant search results were found.'**
  String get toolResultWebSearchNotFound;

  /// No description provided for @toolResultWebSearchNotFoundFrom.
  ///
  /// In en, this message translates to:
  /// **'No relevant search results were found ({sources} explicitly returned no results).'**
  String toolResultWebSearchNotFoundFrom(Object sources);

  /// No description provided for @toolResultWebSearchIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Search incomplete: {sources} explicitly returned no results; other engines were unavailable or returned pages that could not be parsed: {failures}'**
  String toolResultWebSearchIncomplete(Object sources, Object failures);

  /// No description provided for @toolResultWebSearchUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Error: All search engines are unavailable. {failures}'**
  String toolResultWebSearchUnavailable(Object failures);

  /// No description provided for @toolResultWebSearchResultsHeader.
  ///
  /// In en, this message translates to:
  /// **'Search results from {source}:'**
  String toolResultWebSearchResultsHeader(Object source);

  /// No description provided for @toolResultWebSearchLinkLabel.
  ///
  /// In en, this message translates to:
  /// **'Link'**
  String get toolResultWebSearchLinkLabel;

  /// No description provided for @toolResultWebSearchSummaryLabel.
  ///
  /// In en, this message translates to:
  /// **'Summary'**
  String get toolResultWebSearchSummaryLabel;

  /// No description provided for @toolResultWebSearchEmptyResults.
  ///
  /// In en, this message translates to:
  /// **'No relevant search results were found.'**
  String get toolResultWebSearchEmptyResults;

  /// No description provided for @toolResultTodoInvalid.
  ///
  /// In en, this message translates to:
  /// **'Error: The todos parameter must be an array (omit it or pass null to read the todo list).'**
  String get toolResultTodoInvalid;

  /// No description provided for @toolResultTodoEmpty.
  ///
  /// In en, this message translates to:
  /// **'There are no todo items yet.'**
  String get toolResultTodoEmpty;

  /// No description provided for @toolResultTodoCount.
  ///
  /// In en, this message translates to:
  /// **'Active todo items: {count}'**
  String toolResultTodoCount(Object count);

  /// No description provided for @toolResultMcpReconnectFailed.
  ///
  /// In en, this message translates to:
  /// **'Error: Could not reconnect to MCP server \"{server}\".'**
  String toolResultMcpReconnectFailed(Object server);

  /// No description provided for @toolResultMcpUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Error: MCP server \"{server}\" is currently unavailable.'**
  String toolResultMcpUnavailable(Object server);

  /// No description provided for @toolResultMcpNoTools.
  ///
  /// In en, this message translates to:
  /// **'Error: MCP server \"{server}\" failed to connect or returned no tools. Check the server configuration.'**
  String toolResultMcpNoTools(Object server);

  /// No description provided for @toolResultMcpAliasedName.
  ///
  /// In en, this message translates to:
  /// **'Real tool \"{tool}\" is published under the call name \"{alias}\" on this server.'**
  String toolResultMcpAliasedName(Object tool, Object alias);

  /// No description provided for @toolResultMcpDuplicateNames.
  ///
  /// In en, this message translates to:
  /// **'Tool \"{tool}\" is provided by multiple MCP servers; use the matching call name: {routes}.'**
  String toolResultMcpDuplicateNames(Object tool, Object routes);

  /// No description provided for @toolResultMcpAliasedConflict.
  ///
  /// In en, this message translates to:
  /// **'Error: Real tool \"{tool}\" has a name conflict. Use one of the call names listed above.'**
  String toolResultMcpAliasedConflict(Object tool);

  /// No description provided for @toolResultMcpMissingTool.
  ///
  /// In en, this message translates to:
  /// **'Error: MCP server \"{server}\" has no tool named \"{tool}\".'**
  String toolResultMcpMissingTool(Object server, Object tool);

  /// No description provided for @toolResultMcpAvailableTools.
  ///
  /// In en, this message translates to:
  /// **'Tools available on this server: {tools}. Use these names instead.'**
  String toolResultMcpAvailableTools(Object tools);

  /// No description provided for @toolResultMcpAliasConflict.
  ///
  /// In en, this message translates to:
  /// **'Error: MCP tool \"{tool}\" currently has a conflicting alias. Use the matching call name: {routes}.'**
  String toolResultMcpAliasConflict(Object tool, Object routes);

  /// No description provided for @toolResultToolDisabled.
  ///
  /// In en, this message translates to:
  /// **'Error: Tool \"{tool}\" is disabled.'**
  String toolResultToolDisabled(Object tool);

  /// No description provided for @toolResultToolUnknown.
  ///
  /// In en, this message translates to:
  /// **'Error: Unknown tool \"{tool}\"'**
  String toolResultToolUnknown(Object tool);

  /// No description provided for @toolResultWebSearchFallbackNoResults.
  ///
  /// In en, this message translates to:
  /// **'returned no results'**
  String get toolResultWebSearchFallbackNoResults;

  /// No description provided for @toolResultWebSearchFallbackUnavailable.
  ///
  /// In en, this message translates to:
  /// **'is temporarily unavailable'**
  String get toolResultWebSearchFallbackUnavailable;

  /// No description provided for @toolResultMcpServerRoute.
  ///
  /// In en, this message translates to:
  /// **'(MCP server {server})'**
  String toolResultMcpServerRoute(Object server);

  /// No description provided for @toolResultWebSearchUnparsedResults.
  ///
  /// In en, this message translates to:
  /// **'returned a page that could not be parsed'**
  String get toolResultWebSearchUnparsedResults;

  /// No description provided for @toolResultSearchTitleLabel.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get toolResultSearchTitleLabel;

  /// No description provided for @toolResultSearchContentLabel.
  ///
  /// In en, this message translates to:
  /// **'Content'**
  String get toolResultSearchContentLabel;

  /// No description provided for @toolResultHttpApiKeyMissing.
  ///
  /// In en, this message translates to:
  /// **'Error: {provider} API key is not configured. Configure it in settings.'**
  String toolResultHttpApiKeyMissing(Object provider);

  /// No description provided for @toolResultHttpUrlMissing.
  ///
  /// In en, this message translates to:
  /// **'Error: {provider} instance URL is not configured. Configure it in settings.'**
  String toolResultHttpUrlMissing(Object provider);

  /// No description provided for @toolResultHttpRequestFailedStatus.
  ///
  /// In en, this message translates to:
  /// **'Error: {provider} request failed (HTTP {statusCode})'**
  String toolResultHttpRequestFailedStatus(Object provider, Object statusCode);

  /// No description provided for @toolResultHttpRequestFailed.
  ///
  /// In en, this message translates to:
  /// **'Error: {provider} request failed: {detail}'**
  String toolResultHttpRequestFailed(Object provider, Object detail);

  /// No description provided for @toolResultHttpUnknownTool.
  ///
  /// In en, this message translates to:
  /// **'Error: Unknown HTTP tool \"{provider}\"'**
  String toolResultHttpUnknownTool(Object provider);

  /// No description provided for @toolResultMcpNotConnected.
  ///
  /// In en, this message translates to:
  /// **'Error: MCP server \"{server}\" is not connected.'**
  String toolResultMcpNotConnected(Object server);

  /// No description provided for @toolResultMcpNoResponse.
  ///
  /// In en, this message translates to:
  /// **'Error: No response from MCP tool \"{tool}\".'**
  String toolResultMcpNoResponse(Object tool);

  /// No description provided for @toolResultMcpCallFailed.
  ///
  /// In en, this message translates to:
  /// **'Error: {detail}'**
  String toolResultMcpCallFailed(Object detail);

  /// No description provided for @httpToolBraveDescription.
  ///
  /// In en, this message translates to:
  /// **'Search the web with the Brave Search API. Requires an API key.'**
  String get httpToolBraveDescription;

  /// No description provided for @httpToolBochaDescription.
  ///
  /// In en, this message translates to:
  /// **'Search the web with the Bocha AI Search API. Requires an API key.'**
  String get httpToolBochaDescription;

  /// No description provided for @httpToolQueritDescription.
  ///
  /// In en, this message translates to:
  /// **'Search the web with Querit Search. Requires an API key.'**
  String get httpToolQueritDescription;

  /// No description provided for @httpToolSearxngDescription.
  ///
  /// In en, this message translates to:
  /// **'A privacy-focused, self-hosted metasearch engine that aggregates search sources. Requires an instance URL.'**
  String get httpToolSearxngDescription;

  /// No description provided for @httpToolSearchQueryDescription.
  ///
  /// In en, this message translates to:
  /// **'Search terms.'**
  String get httpToolSearchQueryDescription;

  /// No description provided for @httpToolSearchCountDescription.
  ///
  /// In en, this message translates to:
  /// **'Number of results to return.'**
  String get httpToolSearchCountDescription;

  /// No description provided for @httpToolSearchCountMax20Description.
  ///
  /// In en, this message translates to:
  /// **'Number of results to return (maximum 20).'**
  String get httpToolSearchCountMax20Description;

  /// No description provided for @backupRestoreApkgImportSummary.
  ///
  /// In en, this message translates to:
  /// **'Imported {decks} decks, {notes} notes, and {cards} cards'**
  String backupRestoreApkgImportSummary(int decks, int notes, int cards);

  /// No description provided for @backupRestoreApkgFileNotFound.
  ///
  /// In en, this message translates to:
  /// **'The selected .apkg file could not be found: {path}'**
  String backupRestoreApkgFileNotFound(String path);

  /// No description provided for @backupRestoreApkgInvalidArchive.
  ///
  /// In en, this message translates to:
  /// **'The selected .apkg file is damaged or is not a valid archive.'**
  String get backupRestoreApkgInvalidArchive;

  /// No description provided for @backupRestoreApkgCollectionMissing.
  ///
  /// In en, this message translates to:
  /// **'The .apkg file does not contain collection.anki2.'**
  String get backupRestoreApkgCollectionMissing;

  /// No description provided for @backupRestoreApkgTargetMissing.
  ///
  /// In en, this message translates to:
  /// **'Open Anki flashcards before importing or exporting a deck: {path}'**
  String backupRestoreApkgTargetMissing(String path);

  /// No description provided for @backupRestoreApkgDatabaseCorrupt.
  ///
  /// In en, this message translates to:
  /// **'The Anki collection database is damaged.'**
  String get backupRestoreApkgDatabaseCorrupt;

  /// No description provided for @backupRestoreApkgLocalFileFailure.
  ///
  /// In en, this message translates to:
  /// **'Could not access the local Anki file: {path}'**
  String backupRestoreApkgLocalFileFailure(String path);

  /// No description provided for @backupRestoreApkgUnexpectedError.
  ///
  /// In en, this message translates to:
  /// **'The .apkg operation failed while accessing this path: {path}'**
  String backupRestoreApkgUnexpectedError(String path);

  /// No description provided for @backupRestoreApkgOperationFailed.
  ///
  /// In en, this message translates to:
  /// **'The .apkg operation failed because the file or database could not be read.'**
  String get backupRestoreApkgOperationFailed;

  /// No description provided for @backupRestoreApkgExportFailed.
  ///
  /// In en, this message translates to:
  /// **'The Anki deck could not be packaged from this database: {path}'**
  String backupRestoreApkgExportFailed(String path);

  /// No description provided for @ankiSyncStatusProtocolFailed.
  ///
  /// In en, this message translates to:
  /// **'The sync server response is invalid or incomplete. Check that the server supports Anki sync v10.'**
  String get ankiSyncStatusProtocolFailed;

  /// No description provided for @ankiSyncStatusLoginRequired.
  ///
  /// In en, this message translates to:
  /// **'Log in to Anki sync before continuing.'**
  String get ankiSyncStatusLoginRequired;

  /// No description provided for @ankiSyncStatusInvalidServerUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid HTTP or HTTPS sync server address.'**
  String get ankiSyncStatusInvalidServerUrl;

  /// No description provided for @ankiSyncStatusHttpsRequired.
  ///
  /// In en, this message translates to:
  /// **'Remote self-hosted sync servers must use HTTPS.'**
  String get ankiSyncStatusHttpsRequired;

  /// No description provided for @ankiSyncStatusConnectionTimeout.
  ///
  /// In en, this message translates to:
  /// **'The sync request timed out. Check the server address and network, then retry.'**
  String get ankiSyncStatusConnectionTimeout;

  /// No description provided for @ankiSyncStatusTlsFailure.
  ///
  /// In en, this message translates to:
  /// **'The server certificate could not be verified. Check the certificate or configure a custom CA.'**
  String get ankiSyncStatusTlsFailure;

  /// No description provided for @ankiSyncStatusConnectionFailure.
  ///
  /// In en, this message translates to:
  /// **'Could not connect to the sync server. Check the address and network.'**
  String get ankiSyncStatusConnectionFailure;

  /// No description provided for @ankiSyncStatusRequestFailure.
  ///
  /// In en, this message translates to:
  /// **'The sync request failed. Check the server and network, then retry.'**
  String get ankiSyncStatusRequestFailure;

  /// No description provided for @ankiSyncStatusServerHttpError.
  ///
  /// In en, this message translates to:
  /// **'The sync server returned HTTP {statusCode}.'**
  String ankiSyncStatusServerHttpError(int statusCode);

  /// No description provided for @ankiSyncStatusResponseTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The sync response exceeded the {limitMb} MB limit.'**
  String ankiSyncStatusResponseTooLarge(int limitMb);

  /// No description provided for @ankiSyncStatusLocalFileFailure.
  ///
  /// In en, this message translates to:
  /// **'A local sync file could not be read or cleaned up. Check disk access and retry.'**
  String get ankiSyncStatusLocalFileFailure;

  /// No description provided for @ankiSyncStatusCollectionInvalid.
  ///
  /// In en, this message translates to:
  /// **'The collection could not be opened, updated, or passed SQLite/schema validation. Restore a valid collection or download it again.'**
  String get ankiSyncStatusCollectionInvalid;

  /// No description provided for @ankiSyncStatusServerAuthRejected.
  ///
  /// In en, this message translates to:
  /// **'The sync server rejected the request (HTTP {statusCode}). Check the login credentials and server permissions.'**
  String ankiSyncStatusServerAuthRejected(int statusCode);

  /// No description provided for @ankiSyncStatusServerEndpointNotFound.
  ///
  /// In en, this message translates to:
  /// **'The sync endpoint could not be found (HTTP {statusCode}). Check the server address.'**
  String ankiSyncStatusServerEndpointNotFound(int statusCode);

  /// No description provided for @ankiSyncStatusMediaProtocolFailed.
  ///
  /// In en, this message translates to:
  /// **'The media sync server returned an invalid response. Check that it supports Anki media sync and try again.'**
  String get ankiSyncStatusMediaProtocolFailed;

  /// No description provided for @ankiSyncStatusMediaIndexCorrupt.
  ///
  /// In en, this message translates to:
  /// **'The local media sync index is corrupted. Reset media sync data and try again.'**
  String get ankiSyncStatusMediaIndexCorrupt;

  /// No description provided for @ankiSyncStatusMediaIndexFailure.
  ///
  /// In en, this message translates to:
  /// **'The local media sync index could not be read or updated.'**
  String get ankiSyncStatusMediaIndexFailure;

  /// No description provided for @ankiSyncStatusMediaChecksumMismatch.
  ///
  /// In en, this message translates to:
  /// **'A downloaded media file failed checksum validation. Retry media sync.'**
  String get ankiSyncStatusMediaChecksumMismatch;

  /// No description provided for @ankiSyncStatusMediaFilenameConflict.
  ///
  /// In en, this message translates to:
  /// **'The media file “{filename}” has conflicting local and server changes. Back it up and resolve the name conflict before retrying.'**
  String ankiSyncStatusMediaFilenameConflict(String filename);

  /// No description provided for @ankiSyncStatusMediaInvalidFilename.
  ///
  /// In en, this message translates to:
  /// **'The media filename “{filename}” cannot be synchronized. Rename it to a valid Anki filename and retry.'**
  String ankiSyncStatusMediaInvalidFilename(String filename);

  /// No description provided for @ankiSyncStatusMediaFileSizeLimit.
  ///
  /// In en, this message translates to:
  /// **'A media file is empty or exceeds the {limitMb} MB limit.'**
  String ankiSyncStatusMediaFileSizeLimit(int limitMb);

  /// No description provided for @ankiSyncStatusMediaBatchLimitExceeded.
  ///
  /// In en, this message translates to:
  /// **'The media archive contains {count} entries; the maximum is {limit} including its manifest.'**
  String ankiSyncStatusMediaBatchLimitExceeded(int count, int limit);

  /// No description provided for @ankiSyncStatusMediaSanityCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Media sync verification failed. Retry the sync.'**
  String get ankiSyncStatusMediaSanityCheckFailed;

  /// No description provided for @ankiWebSyncUnsupportedPlatform.
  ///
  /// In en, this message translates to:
  /// **'Sign in to AnkiWeb to sync on web. Open Anki settings with the cloud icon to log in.'**
  String get ankiWebSyncUnsupportedPlatform;

  /// No description provided for @ankiWebDecksUnsupportedPlatform.
  ///
  /// In en, this message translates to:
  /// **'To browse or manage decks on web, sign in to AnkiWeb using the cloud icon.'**
  String get ankiWebDecksUnsupportedPlatform;

  /// No description provided for @ankiStatsUnsupportedPlatform.
  ///
  /// In en, this message translates to:
  /// **'Anki statistics are unavailable on this platform.'**
  String get ankiStatsUnsupportedPlatform;

  /// No description provided for @ankiSyncStatusDeviceClockMismatch.
  ///
  /// In en, this message translates to:
  /// **'The device clock differs from the sync server by more than 5 minutes. Correct the clock and try again.'**
  String get ankiSyncStatusDeviceClockMismatch;

  /// No description provided for @ankiSyncStatusFullDownloadRequired.
  ///
  /// In en, this message translates to:
  /// **'The sync sanity check failed and local changes were rolled back. Download the server collection in full, then try again.'**
  String get ankiSyncStatusFullDownloadRequired;

  /// No description provided for @ankiSyncStatusFullTransferRequired.
  ///
  /// In en, this message translates to:
  /// **'This collection cannot be synchronized incrementally. Choose a full upload or download to continue.'**
  String get ankiSyncStatusFullTransferRequired;

  /// No description provided for @ankiSyncStatusIncrementalSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'Incremental sync could not complete. Check the server and connection, then try again.'**
  String get ankiSyncStatusIncrementalSyncFailed;

  /// No description provided for @emojiCategorySmileys.
  ///
  /// In en, this message translates to:
  /// **'Smileys'**
  String get emojiCategorySmileys;

  /// No description provided for @emojiCategoryPeople.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get emojiCategoryPeople;

  /// No description provided for @emojiCategoryAnimals.
  ///
  /// In en, this message translates to:
  /// **'Animals'**
  String get emojiCategoryAnimals;

  /// No description provided for @emojiCategoryFood.
  ///
  /// In en, this message translates to:
  /// **'Food'**
  String get emojiCategoryFood;

  /// No description provided for @emojiCategoryActivities.
  ///
  /// In en, this message translates to:
  /// **'Activities'**
  String get emojiCategoryActivities;

  /// No description provided for @emojiCategoryTravel.
  ///
  /// In en, this message translates to:
  /// **'Travel'**
  String get emojiCategoryTravel;

  /// No description provided for @emojiCategoryObjects.
  ///
  /// In en, this message translates to:
  /// **'Objects'**
  String get emojiCategoryObjects;

  /// No description provided for @emojiCategorySymbols.
  ///
  /// In en, this message translates to:
  /// **'Symbols'**
  String get emojiCategorySymbols;

  /// No description provided for @emojiCategoryFlags.
  ///
  /// In en, this message translates to:
  /// **'Flags'**
  String get emojiCategoryFlags;

  /// No description provided for @languageNameSpanish.
  ///
  /// In en, this message translates to:
  /// **'Spanish'**
  String get languageNameSpanish;

  /// No description provided for @languageNameJapanese.
  ///
  /// In en, this message translates to:
  /// **'Japanese'**
  String get languageNameJapanese;

  /// No description provided for @languageNameFrench.
  ///
  /// In en, this message translates to:
  /// **'French'**
  String get languageNameFrench;

  /// No description provided for @languageNameGerman.
  ///
  /// In en, this message translates to:
  /// **'German'**
  String get languageNameGerman;

  /// No description provided for @languageNameArabic.
  ///
  /// In en, this message translates to:
  /// **'Arabic'**
  String get languageNameArabic;

  /// No description provided for @fileManagerDeleteEmptyFolderWithSubfoldersConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete empty folder “{name}”? {count, plural, one{Its 1 nested folder will also be deleted.} other{Its {count} nested folders will also be deleted.}}'**
  String fileManagerDeleteEmptyFolderWithSubfoldersConfirm(
    num count,
    Object name,
  );

  /// No description provided for @providerMaxUploadSizePositive.
  ///
  /// In en, this message translates to:
  /// **'Maximum upload size must be a positive number.'**
  String get providerMaxUploadSizePositive;

  /// Explains how to repair an invalid stored OCR temperature.
  ///
  /// In en, this message translates to:
  /// **'Stored temperature is outside 0–2. Adjust the slider or turn it off before saving.'**
  String get ocrSamplingTemperatureOutOfRange;

  /// Explains how to repair an invalid stored OCR top-P value.
  ///
  /// In en, this message translates to:
  /// **'Stored top-P is outside 0–1. Adjust the slider or turn it off before saving.'**
  String get ocrSamplingTopPOutOfRange;

  /// Explains why an invalid enabled OCR sampling setting must be repaired before saving.
  ///
  /// In en, this message translates to:
  /// **'Adjust each out-of-range sampling slider or turn it off before saving.'**
  String get ocrSamplingSliderRepairRequired;

  /// No description provided for @endpointResponsesApi.
  ///
  /// In en, this message translates to:
  /// **'OpenAI Responses API'**
  String get endpointResponsesApi;

  /// No description provided for @providerResponsesEndpointHelp.
  ///
  /// In en, this message translates to:
  /// **'Use the Responses URL configured for this provider, such as /v1/responses. Stroom sends it as configured.'**
  String get providerResponsesEndpointHelp;

  /// No description provided for @assistantSchemaNonEmptyString.
  ///
  /// In en, this message translates to:
  /// **'Non-empty string'**
  String get assistantSchemaNonEmptyString;

  /// No description provided for @assistantSchemaIso8601OptionalString.
  ///
  /// In en, this message translates to:
  /// **'ISO 8601 string, optional'**
  String get assistantSchemaIso8601OptionalString;

  /// No description provided for @assistantSchemaOptionalObject.
  ///
  /// In en, this message translates to:
  /// **'Optional object'**
  String get assistantSchemaOptionalObject;

  /// No description provided for @assistantSchemaObjectList.
  ///
  /// In en, this message translates to:
  /// **'Object list'**
  String get assistantSchemaObjectList;

  /// No description provided for @assistantSchemaSameOriginRelativePath.
  ///
  /// In en, this message translates to:
  /// **'Same-origin relative path'**
  String get assistantSchemaSameOriginRelativePath;

  /// No description provided for @assistantSchemaSha256HexString.
  ///
  /// In en, this message translates to:
  /// **'64-character hexadecimal string'**
  String get assistantSchemaSha256HexString;

  /// No description provided for @assistantSchemaOptionalStringList.
  ///
  /// In en, this message translates to:
  /// **'Optional string list'**
  String get assistantSchemaOptionalStringList;

  /// No description provided for @assistantSchemaPositiveInteger.
  ///
  /// In en, this message translates to:
  /// **'Positive integer'**
  String get assistantSchemaPositiveInteger;

  /// No description provided for @assistantSchemaInteger.
  ///
  /// In en, this message translates to:
  /// **'Integer'**
  String get assistantSchemaInteger;

  /// No description provided for @assistantSchemaModelConfiguredOnDevice.
  ///
  /// In en, this message translates to:
  /// **'Model configured on this device'**
  String get assistantSchemaModelConfiguredOnDevice;

  /// No description provided for @assistantSchemaOptionalStringListNoTools.
  ///
  /// In en, this message translates to:
  /// **'Optional string list (no tools currently available)'**
  String get assistantSchemaOptionalStringListNoTools;

  /// No description provided for @assistantSchemaOptionalString.
  ///
  /// In en, this message translates to:
  /// **'Optional string'**
  String get assistantSchemaOptionalString;

  /// No description provided for @assistantSchemaString.
  ///
  /// In en, this message translates to:
  /// **'String'**
  String get assistantSchemaString;

  /// No description provided for @assistantSchemaCharacterRangeBool.
  ///
  /// In en, this message translates to:
  /// **'100–100000 characters / bool'**
  String get assistantSchemaCharacterRangeBool;

  /// No description provided for @attachmentHealth.
  ///
  /// In en, this message translates to:
  /// **'Attachment health'**
  String get attachmentHealth;

  /// No description provided for @attachmentMissing.
  ///
  /// In en, this message translates to:
  /// **'Original missing'**
  String get attachmentMissing;

  /// No description provided for @attachmentPreviewOnly.
  ///
  /// In en, this message translates to:
  /// **'Preview only'**
  String get attachmentPreviewOnly;

  /// No description provided for @attachmentRelink.
  ///
  /// In en, this message translates to:
  /// **'Relink file'**
  String get attachmentRelink;

  /// No description provided for @attachmentCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not check or save attachments. Please retry.'**
  String get attachmentCheckFailed;

  /// No description provided for @attachmentMismatch.
  ///
  /// In en, this message translates to:
  /// **'The file size or content does not match the original.'**
  String get attachmentMismatch;

  /// No description provided for @attachmentFixed.
  ///
  /// In en, this message translates to:
  /// **'Attachment restored'**
  String get attachmentFixed;

  /// No description provided for @attachmentScan.
  ///
  /// In en, this message translates to:
  /// **'Check files'**
  String get attachmentScan;

  /// No description provided for @attachmentDraft.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get attachmentDraft;

  /// No description provided for @attachmentTotal.
  ///
  /// In en, this message translates to:
  /// **'Attachments'**
  String get attachmentTotal;

  /// No description provided for @attachmentRepair.
  ///
  /// In en, this message translates to:
  /// **'Find local copy'**
  String get attachmentRepair;

  /// No description provided for @attachmentExportIssues.
  ///
  /// In en, this message translates to:
  /// **'Attachment issues ({count})'**
  String attachmentExportIssues(int count);

  /// No description provided for @attachmentExportExplanation.
  ///
  /// In en, this message translates to:
  /// **'Some original files are missing or have invalid references. Continuing keeps the messages and attachment details. Stroom will try to repair the affected attachments at the next startup.'**
  String get attachmentExportExplanation;

  /// No description provided for @attachmentExportContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue backup'**
  String get attachmentExportContinue;

  /// No description provided for @mermaidWorkspaceXychart.
  ///
  /// In en, this message translates to:
  /// **'Bar and line chart'**
  String get mermaidWorkspaceXychart;

  /// No description provided for @mermaidWorkspaceArchitecture.
  ///
  /// In en, this message translates to:
  /// **'Architecture'**
  String get mermaidWorkspaceArchitecture;

  /// No description provided for @mermaidWorkspaceC4.
  ///
  /// In en, this message translates to:
  /// **'C4 architecture'**
  String get mermaidWorkspaceC4;

  /// No description provided for @mermaidWorkspaceKanban.
  ///
  /// In en, this message translates to:
  /// **'Kanban'**
  String get mermaidWorkspaceKanban;

  /// No description provided for @mermaidWorkspaceRadar.
  ///
  /// In en, this message translates to:
  /// **'Radar chart'**
  String get mermaidWorkspaceRadar;

  /// No description provided for @mermaidWorkspaceSankey.
  ///
  /// In en, this message translates to:
  /// **'Sankey diagram'**
  String get mermaidWorkspaceSankey;

  /// No description provided for @mermaidWorkspaceQuadrant.
  ///
  /// In en, this message translates to:
  /// **'Quadrant chart'**
  String get mermaidWorkspaceQuadrant;

  /// No description provided for @mermaidWorkspaceTreemap.
  ///
  /// In en, this message translates to:
  /// **'Treemap'**
  String get mermaidWorkspaceTreemap;

  /// No description provided for @mermaidWorkspaceVenn.
  ///
  /// In en, this message translates to:
  /// **'Venn diagram'**
  String get mermaidWorkspaceVenn;

  /// No description provided for @mermaidWorkspacePacket.
  ///
  /// In en, this message translates to:
  /// **'Packet diagram'**
  String get mermaidWorkspacePacket;

  /// No description provided for @mermaidWorkspaceIshikawa.
  ///
  /// In en, this message translates to:
  /// **'Fishbone diagram'**
  String get mermaidWorkspaceIshikawa;

  /// No description provided for @mermaidWorkspaceCynefin.
  ///
  /// In en, this message translates to:
  /// **'Cynefin framework'**
  String get mermaidWorkspaceCynefin;

  /// No description provided for @mermaidWorkspaceEventModeling.
  ///
  /// In en, this message translates to:
  /// **'Event modeling'**
  String get mermaidWorkspaceEventModeling;

  /// No description provided for @mermaidWorkspaceRailroad.
  ///
  /// In en, this message translates to:
  /// **'Railroad diagram'**
  String get mermaidWorkspaceRailroad;

  /// No description provided for @mermaidWorkspaceWardley.
  ///
  /// In en, this message translates to:
  /// **'Wardley map'**
  String get mermaidWorkspaceWardley;

  /// No description provided for @mermaidWorkspaceNewchart.
  ///
  /// In en, this message translates to:
  /// **'New chart'**
  String get mermaidWorkspaceNewchart;

  /// No description provided for @mermaidWorkspacePastecode.
  ///
  /// In en, this message translates to:
  /// **'Paste code'**
  String get mermaidWorkspacePastecode;

  /// No description provided for @mermaidWorkspaceSearchcharts.
  ///
  /// In en, this message translates to:
  /// **'Search charts'**
  String get mermaidWorkspaceSearchcharts;

  /// No description provided for @mermaidWorkspaceAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get mermaidWorkspaceAll;

  /// No description provided for @mermaidWorkspaceLogic.
  ///
  /// In en, this message translates to:
  /// **'Logic'**
  String get mermaidWorkspaceLogic;

  /// No description provided for @mermaidWorkspaceData.
  ///
  /// In en, this message translates to:
  /// **'Data'**
  String get mermaidWorkspaceData;

  /// No description provided for @mermaidWorkspaceSoftware.
  ///
  /// In en, this message translates to:
  /// **'Software'**
  String get mermaidWorkspaceSoftware;

  /// No description provided for @mermaidWorkspacePlanning.
  ///
  /// In en, this message translates to:
  /// **'Planning'**
  String get mermaidWorkspacePlanning;

  /// No description provided for @mermaidWorkspaceAnalysis.
  ///
  /// In en, this message translates to:
  /// **'Analysis'**
  String get mermaidWorkspaceAnalysis;

  /// No description provided for @mermaidWorkspaceRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get mermaidWorkspaceRecent;

  /// No description provided for @mermaidWorkspaceAllcharts.
  ///
  /// In en, this message translates to:
  /// **'All charts'**
  String get mermaidWorkspaceAllcharts;

  /// No description provided for @mermaidWorkspaceNomatches.
  ///
  /// In en, this message translates to:
  /// **'No matches'**
  String get mermaidWorkspaceNomatches;

  /// No description provided for @mermaidWorkspaceView.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get mermaidWorkspaceView;

  /// No description provided for @mermaidWorkspaceVisualeditor.
  ///
  /// In en, this message translates to:
  /// **'Visual editor'**
  String get mermaidWorkspaceVisualeditor;

  /// No description provided for @mermaidWorkspaceAutomatic.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get mermaidWorkspaceAutomatic;

  /// No description provided for @mermaidWorkspaceStacked.
  ///
  /// In en, this message translates to:
  /// **'Stacked'**
  String get mermaidWorkspaceStacked;

  /// No description provided for @mermaidWorkspaceSidebyside.
  ///
  /// In en, this message translates to:
  /// **'Side by side'**
  String get mermaidWorkspaceSidebyside;

  /// No description provided for @mermaidWorkspaceResizepanels.
  ///
  /// In en, this message translates to:
  /// **'Resize panels'**
  String get mermaidWorkspaceResizepanels;

  /// No description provided for @mermaidWorkspaceCodeonly.
  ///
  /// In en, this message translates to:
  /// **'Code only'**
  String get mermaidWorkspaceCodeonly;

  /// No description provided for @mermaidWorkspaceLastvalidpreview.
  ///
  /// In en, this message translates to:
  /// **'Last valid preview'**
  String get mermaidWorkspaceLastvalidpreview;

  /// No description provided for @mermaidWorkspaceReferencedvalue.
  ///
  /// In en, this message translates to:
  /// **'Read only because this value is referenced'**
  String get mermaidWorkspaceReferencedvalue;

  /// No description provided for @mermaidWorkspaceRenametaskID.
  ///
  /// In en, this message translates to:
  /// **'Rename this task ID in code first'**
  String get mermaidWorkspaceRenametaskID;

  /// No description provided for @mermaidWorkspaceProtecteditem.
  ///
  /// In en, this message translates to:
  /// **'Deletion is unavailable to preserve the diagram structure'**
  String get mermaidWorkspaceProtecteditem;

  /// No description provided for @mermaidWorkspaceChecksource.
  ///
  /// In en, this message translates to:
  /// **'Check source'**
  String get mermaidWorkspaceChecksource;

  /// No description provided for @mermaidWorkspaceCheckfields.
  ///
  /// In en, this message translates to:
  /// **'Check fields'**
  String get mermaidWorkspaceCheckfields;

  /// No description provided for @mermaidWorkspaceAddstep.
  ///
  /// In en, this message translates to:
  /// **'Add step'**
  String get mermaidWorkspaceAddstep;

  /// No description provided for @mermaidWorkspaceAdddecision.
  ///
  /// In en, this message translates to:
  /// **'Add decision'**
  String get mermaidWorkspaceAdddecision;

  /// No description provided for @mermaidWorkspaceConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get mermaidWorkspaceConnect;

  /// No description provided for @mermaidWorkspaceStyle.
  ///
  /// In en, this message translates to:
  /// **'Style'**
  String get mermaidWorkspaceStyle;

  /// No description provided for @mermaidWorkspaceNode.
  ///
  /// In en, this message translates to:
  /// **'Node'**
  String get mermaidWorkspaceNode;

  /// No description provided for @mermaidWorkspaceEditnode.
  ///
  /// In en, this message translates to:
  /// **'Edit node'**
  String get mermaidWorkspaceEditnode;

  /// No description provided for @mermaidWorkspaceNodename.
  ///
  /// In en, this message translates to:
  /// **'Node name'**
  String get mermaidWorkspaceNodename;

  /// No description provided for @mermaidWorkspaceNodetype.
  ///
  /// In en, this message translates to:
  /// **'Node type'**
  String get mermaidWorkspaceNodetype;

  /// No description provided for @mermaidWorkspaceStep.
  ///
  /// In en, this message translates to:
  /// **'Step'**
  String get mermaidWorkspaceStep;

  /// No description provided for @mermaidWorkspaceDecision.
  ///
  /// In en, this message translates to:
  /// **'Decision'**
  String get mermaidWorkspaceDecision;

  /// No description provided for @mermaidWorkspaceStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get mermaidWorkspaceStart;

  /// No description provided for @mermaidWorkspaceEnd.
  ///
  /// In en, this message translates to:
  /// **'End'**
  String get mermaidWorkspaceEnd;

  /// No description provided for @mermaidWorkspaceFrom.
  ///
  /// In en, this message translates to:
  /// **'From'**
  String get mermaidWorkspaceFrom;

  /// No description provided for @mermaidWorkspaceTo.
  ///
  /// In en, this message translates to:
  /// **'To'**
  String get mermaidWorkspaceTo;

  /// No description provided for @mermaidWorkspaceEdge.
  ///
  /// In en, this message translates to:
  /// **'Edge'**
  String get mermaidWorkspaceEdge;

  /// No description provided for @mermaidWorkspaceLabel.
  ///
  /// In en, this message translates to:
  /// **'Label'**
  String get mermaidWorkspaceLabel;

  /// No description provided for @mermaidWorkspaceDirection.
  ///
  /// In en, this message translates to:
  /// **'Direction'**
  String get mermaidWorkspaceDirection;

  /// No description provided for @mermaidWorkspaceToptobottom.
  ///
  /// In en, this message translates to:
  /// **'Top to bottom'**
  String get mermaidWorkspaceToptobottom;

  /// No description provided for @mermaidWorkspaceBottomtotop.
  ///
  /// In en, this message translates to:
  /// **'Bottom to top'**
  String get mermaidWorkspaceBottomtotop;

  /// No description provided for @mermaidWorkspaceLefttoright.
  ///
  /// In en, this message translates to:
  /// **'Left to right'**
  String get mermaidWorkspaceLefttoright;

  /// No description provided for @mermaidWorkspaceRighttoleft.
  ///
  /// In en, this message translates to:
  /// **'Right to left'**
  String get mermaidWorkspaceRighttoleft;

  /// No description provided for @mermaidWorkspaceUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get mermaidWorkspaceUndo;

  /// No description provided for @mermaidWorkspaceRedo.
  ///
  /// In en, this message translates to:
  /// **'Redo'**
  String get mermaidWorkspaceRedo;

  /// No description provided for @mermaidWorkspaceEdititems.
  ///
  /// In en, this message translates to:
  /// **'Edit items'**
  String get mermaidWorkspaceEdititems;

  /// No description provided for @mermaidWorkspaceSort.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get mermaidWorkspaceSort;

  /// No description provided for @mermaidWorkspaceHidevalues.
  ///
  /// In en, this message translates to:
  /// **'Hide values'**
  String get mermaidWorkspaceHidevalues;

  /// No description provided for @mermaidWorkspaceShowvalues.
  ///
  /// In en, this message translates to:
  /// **'Show values'**
  String get mermaidWorkspaceShowvalues;

  /// No description provided for @mermaidWorkspaceAdddata.
  ///
  /// In en, this message translates to:
  /// **'Add data'**
  String get mermaidWorkspaceAdddata;

  /// No description provided for @mermaidWorkspaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get mermaidWorkspaceTitle;

  /// No description provided for @mermaidWorkspaceName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get mermaidWorkspaceName;

  /// No description provided for @mermaidWorkspaceSection.
  ///
  /// In en, this message translates to:
  /// **'Section'**
  String get mermaidWorkspaceSection;

  /// No description provided for @mermaidWorkspaceMessage.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get mermaidWorkspaceMessage;

  /// No description provided for @mermaidWorkspaceReply.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get mermaidWorkspaceReply;

  /// No description provided for @mermaidWorkspaceParticipant.
  ///
  /// In en, this message translates to:
  /// **'Participant'**
  String get mermaidWorkspaceParticipant;

  /// No description provided for @mermaidWorkspaceClass.
  ///
  /// In en, this message translates to:
  /// **'Class'**
  String get mermaidWorkspaceClass;

  /// No description provided for @mermaidWorkspaceInheritance.
  ///
  /// In en, this message translates to:
  /// **'Inheritance'**
  String get mermaidWorkspaceInheritance;

  /// No description provided for @mermaidWorkspaceChild.
  ///
  /// In en, this message translates to:
  /// **'Child'**
  String get mermaidWorkspaceChild;

  /// No description provided for @mermaidWorkspaceParent.
  ///
  /// In en, this message translates to:
  /// **'Parent'**
  String get mermaidWorkspaceParent;

  /// No description provided for @mermaidWorkspaceState.
  ///
  /// In en, this message translates to:
  /// **'State'**
  String get mermaidWorkspaceState;

  /// No description provided for @mermaidWorkspaceOnetomany.
  ///
  /// In en, this message translates to:
  /// **'One to many'**
  String get mermaidWorkspaceOnetomany;

  /// No description provided for @mermaidWorkspaceRelation.
  ///
  /// In en, this message translates to:
  /// **'Relation'**
  String get mermaidWorkspaceRelation;

  /// No description provided for @mermaidWorkspaceEntity.
  ///
  /// In en, this message translates to:
  /// **'Entity'**
  String get mermaidWorkspaceEntity;

  /// No description provided for @mermaidWorkspaceTask.
  ///
  /// In en, this message translates to:
  /// **'Task'**
  String get mermaidWorkspaceTask;

  /// No description provided for @mermaidWorkspaceID.
  ///
  /// In en, this message translates to:
  /// **'ID'**
  String get mermaidWorkspaceID;

  /// No description provided for @mermaidWorkspaceDays.
  ///
  /// In en, this message translates to:
  /// **'Days'**
  String get mermaidWorkspaceDays;

  /// No description provided for @mermaidWorkspaceMilestone.
  ///
  /// In en, this message translates to:
  /// **'Milestone'**
  String get mermaidWorkspaceMilestone;

  /// No description provided for @mermaidWorkspaceDate.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get mermaidWorkspaceDate;

  /// No description provided for @mermaidWorkspaceValue.
  ///
  /// In en, this message translates to:
  /// **'Value'**
  String get mermaidWorkspaceValue;

  /// No description provided for @mermaidWorkspaceScore.
  ///
  /// In en, this message translates to:
  /// **'Score'**
  String get mermaidWorkspaceScore;

  /// No description provided for @mermaidWorkspaceActor.
  ///
  /// In en, this message translates to:
  /// **'Actor'**
  String get mermaidWorkspaceActor;

  /// No description provided for @mermaidWorkspaceCommit.
  ///
  /// In en, this message translates to:
  /// **'Commit'**
  String get mermaidWorkspaceCommit;

  /// No description provided for @mermaidWorkspaceBranch.
  ///
  /// In en, this message translates to:
  /// **'Branch'**
  String get mermaidWorkspaceBranch;

  /// No description provided for @mermaidWorkspacePeriod.
  ///
  /// In en, this message translates to:
  /// **'Period'**
  String get mermaidWorkspacePeriod;

  /// No description provided for @mermaidWorkspaceEvent.
  ///
  /// In en, this message translates to:
  /// **'Event'**
  String get mermaidWorkspaceEvent;

  /// No description provided for @mermaidWorkspaceBlock.
  ///
  /// In en, this message translates to:
  /// **'Block'**
  String get mermaidWorkspaceBlock;

  /// No description provided for @mermaidWorkspaceRequirement.
  ///
  /// In en, this message translates to:
  /// **'Requirement'**
  String get mermaidWorkspaceRequirement;

  /// No description provided for @mermaidWorkspaceDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get mermaidWorkspaceDescription;

  /// No description provided for @mermaidWorkspaceDataseries.
  ///
  /// In en, this message translates to:
  /// **'Data series'**
  String get mermaidWorkspaceDataseries;

  /// No description provided for @mermaidWorkspaceKind.
  ///
  /// In en, this message translates to:
  /// **'Kind'**
  String get mermaidWorkspaceKind;

  /// No description provided for @mermaidWorkspaceSeriesname.
  ///
  /// In en, this message translates to:
  /// **'Series name'**
  String get mermaidWorkspaceSeriesname;

  /// No description provided for @mermaidWorkspaceValues.
  ///
  /// In en, this message translates to:
  /// **'Values'**
  String get mermaidWorkspaceValues;

  /// No description provided for @mermaidWorkspaceService.
  ///
  /// In en, this message translates to:
  /// **'Service'**
  String get mermaidWorkspaceService;

  /// No description provided for @mermaidWorkspaceServiceID.
  ///
  /// In en, this message translates to:
  /// **'Service ID'**
  String get mermaidWorkspaceServiceID;

  /// No description provided for @mermaidWorkspaceIcon.
  ///
  /// In en, this message translates to:
  /// **'Icon'**
  String get mermaidWorkspaceIcon;

  /// No description provided for @mermaidWorkspaceGroup.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get mermaidWorkspaceGroup;

  /// No description provided for @mermaidWorkspaceConnection.
  ///
  /// In en, this message translates to:
  /// **'Connection'**
  String get mermaidWorkspaceConnection;

  /// No description provided for @mermaidWorkspaceFromservice.
  ///
  /// In en, this message translates to:
  /// **'From service'**
  String get mermaidWorkspaceFromservice;

  /// No description provided for @mermaidWorkspaceFromside.
  ///
  /// In en, this message translates to:
  /// **'From side'**
  String get mermaidWorkspaceFromside;

  /// No description provided for @mermaidWorkspaceToside.
  ///
  /// In en, this message translates to:
  /// **'To side'**
  String get mermaidWorkspaceToside;

  /// No description provided for @mermaidWorkspaceToservice.
  ///
  /// In en, this message translates to:
  /// **'To service'**
  String get mermaidWorkspaceToservice;

  /// No description provided for @mermaidWorkspacePerson.
  ///
  /// In en, this message translates to:
  /// **'Person'**
  String get mermaidWorkspacePerson;

  /// No description provided for @mermaidWorkspaceRelationship.
  ///
  /// In en, this message translates to:
  /// **'Relationship'**
  String get mermaidWorkspaceRelationship;

  /// No description provided for @mermaidWorkspaceFromID.
  ///
  /// In en, this message translates to:
  /// **'From ID'**
  String get mermaidWorkspaceFromID;

  /// No description provided for @mermaidWorkspaceToID.
  ///
  /// In en, this message translates to:
  /// **'To ID'**
  String get mermaidWorkspaceToID;

  /// No description provided for @mermaidWorkspaceTaskcard.
  ///
  /// In en, this message translates to:
  /// **'Task card'**
  String get mermaidWorkspaceTaskcard;

  /// No description provided for @mermaidWorkspaceTaskID.
  ///
  /// In en, this message translates to:
  /// **'Task ID'**
  String get mermaidWorkspaceTaskID;

  /// No description provided for @mermaidWorkspaceCapabilitycurve.
  ///
  /// In en, this message translates to:
  /// **'Capability curve'**
  String get mermaidWorkspaceCapabilitycurve;

  /// No description provided for @mermaidWorkspaceCurvename.
  ///
  /// In en, this message translates to:
  /// **'Curve name'**
  String get mermaidWorkspaceCurvename;

  /// No description provided for @mermaidWorkspaceAxis.
  ///
  /// In en, this message translates to:
  /// **'Axis'**
  String get mermaidWorkspaceAxis;

  /// No description provided for @mermaidWorkspaceFlow.
  ///
  /// In en, this message translates to:
  /// **'Flow'**
  String get mermaidWorkspaceFlow;

  /// No description provided for @mermaidWorkspaceSource.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get mermaidWorkspaceSource;

  /// No description provided for @mermaidWorkspaceTarget.
  ///
  /// In en, this message translates to:
  /// **'Target'**
  String get mermaidWorkspaceTarget;

  /// No description provided for @mermaidWorkspaceAmount.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get mermaidWorkspaceAmount;

  /// No description provided for @mermaidWorkspacePoint.
  ///
  /// In en, this message translates to:
  /// **'Point'**
  String get mermaidWorkspacePoint;

  /// No description provided for @mermaidWorkspaceXposition.
  ///
  /// In en, this message translates to:
  /// **'X position'**
  String get mermaidWorkspaceXposition;

  /// No description provided for @mermaidWorkspaceYposition.
  ///
  /// In en, this message translates to:
  /// **'Y position'**
  String get mermaidWorkspaceYposition;

  /// No description provided for @mermaidWorkspaceTreemapitem.
  ///
  /// In en, this message translates to:
  /// **'Treemap item'**
  String get mermaidWorkspaceTreemapitem;

  /// No description provided for @mermaidWorkspaceItem.
  ///
  /// In en, this message translates to:
  /// **'Item'**
  String get mermaidWorkspaceItem;

  /// No description provided for @mermaidWorkspaceSet.
  ///
  /// In en, this message translates to:
  /// **'Set'**
  String get mermaidWorkspaceSet;

  /// No description provided for @mermaidWorkspaceSetID.
  ///
  /// In en, this message translates to:
  /// **'Set ID'**
  String get mermaidWorkspaceSetID;

  /// No description provided for @mermaidWorkspaceSize.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get mermaidWorkspaceSize;

  /// No description provided for @mermaidWorkspacePacketfield.
  ///
  /// In en, this message translates to:
  /// **'Packet field'**
  String get mermaidWorkspacePacketfield;

  /// No description provided for @mermaidWorkspaceStartbit.
  ///
  /// In en, this message translates to:
  /// **'Start bit'**
  String get mermaidWorkspaceStartbit;

  /// No description provided for @mermaidWorkspaceEndbit.
  ///
  /// In en, this message translates to:
  /// **'End bit'**
  String get mermaidWorkspaceEndbit;

  /// No description provided for @mermaidWorkspaceCause.
  ///
  /// In en, this message translates to:
  /// **'Cause'**
  String get mermaidWorkspaceCause;

  /// No description provided for @mermaidWorkspaceDomainitem.
  ///
  /// In en, this message translates to:
  /// **'Domain item'**
  String get mermaidWorkspaceDomainitem;

  /// No description provided for @mermaidWorkspaceEventframe.
  ///
  /// In en, this message translates to:
  /// **'Event frame'**
  String get mermaidWorkspaceEventframe;

  /// No description provided for @mermaidWorkspaceFrame.
  ///
  /// In en, this message translates to:
  /// **'Frame'**
  String get mermaidWorkspaceFrame;

  /// No description provided for @mermaidWorkspaceType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get mermaidWorkspaceType;

  /// No description provided for @mermaidWorkspaceGrammarrule.
  ///
  /// In en, this message translates to:
  /// **'Grammar rule'**
  String get mermaidWorkspaceGrammarrule;

  /// No description provided for @mermaidWorkspaceRulename.
  ///
  /// In en, this message translates to:
  /// **'Rule name'**
  String get mermaidWorkspaceRulename;

  /// No description provided for @mermaidWorkspaceExpression.
  ///
  /// In en, this message translates to:
  /// **'Expression'**
  String get mermaidWorkspaceExpression;

  /// No description provided for @mermaidWorkspaceComponent.
  ///
  /// In en, this message translates to:
  /// **'Component'**
  String get mermaidWorkspaceComponent;

  /// No description provided for @mermaidWorkspaceEvolution.
  ///
  /// In en, this message translates to:
  /// **'Evolution'**
  String get mermaidWorkspaceEvolution;

  /// No description provided for @mermaidWorkspaceVisibility.
  ///
  /// In en, this message translates to:
  /// **'Visibility'**
  String get mermaidWorkspaceVisibility;

  /// No description provided for @mermaidWorkspaceEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get mermaidWorkspaceEdit;

  /// No description provided for @mermaidWorkspaceLegend.
  ///
  /// In en, this message translates to:
  /// **'Legend'**
  String get mermaidWorkspaceLegend;

  /// No description provided for @mermaidWorkspaceColor.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get mermaidWorkspaceColor;

  /// No description provided for @mermaidWorkspaceBlue.
  ///
  /// In en, this message translates to:
  /// **'Blue'**
  String get mermaidWorkspaceBlue;

  /// No description provided for @mermaidWorkspaceGreen.
  ///
  /// In en, this message translates to:
  /// **'Green'**
  String get mermaidWorkspaceGreen;

  /// No description provided for @mermaidWorkspaceOrange.
  ///
  /// In en, this message translates to:
  /// **'Orange'**
  String get mermaidWorkspaceOrange;

  /// No description provided for @mermaidWorkspacePurple.
  ///
  /// In en, this message translates to:
  /// **'Purple'**
  String get mermaidWorkspacePurple;

  /// No description provided for @mermaidWorkspaceFit.
  ///
  /// In en, this message translates to:
  /// **'Fit'**
  String get mermaidWorkspaceFit;

  /// No description provided for @mermaidWorkspaceAddbranch.
  ///
  /// In en, this message translates to:
  /// **'Add branch'**
  String get mermaidWorkspaceAddbranch;

  /// No description provided for @mermaidWorkspaceOptional.
  ///
  /// In en, this message translates to:
  /// **'Optional'**
  String get mermaidWorkspaceOptional;

  /// No description provided for @mermaidWorkspaceOwner.
  ///
  /// In en, this message translates to:
  /// **'Owner'**
  String get mermaidWorkspaceOwner;

  /// No description provided for @mermaidWorkspaceAttribute.
  ///
  /// In en, this message translates to:
  /// **'Attribute'**
  String get mermaidWorkspaceAttribute;

  /// No description provided for @mermaidWorkspaceMethod.
  ///
  /// In en, this message translates to:
  /// **'Method'**
  String get mermaidWorkspaceMethod;

  /// No description provided for @mermaidWorkspaceSibling.
  ///
  /// In en, this message translates to:
  /// **'Sibling'**
  String get mermaidWorkspaceSibling;

  /// No description provided for @mermaidWorkspaceLeft.
  ///
  /// In en, this message translates to:
  /// **'Left'**
  String get mermaidWorkspaceLeft;

  /// No description provided for @mermaidWorkspaceRight.
  ///
  /// In en, this message translates to:
  /// **'Right'**
  String get mermaidWorkspaceRight;

  /// No description provided for @mermaidWorkspaceTop.
  ///
  /// In en, this message translates to:
  /// **'Top'**
  String get mermaidWorkspaceTop;

  /// No description provided for @mermaidWorkspaceBottom.
  ///
  /// In en, this message translates to:
  /// **'Bottom'**
  String get mermaidWorkspaceBottom;

  /// No description provided for @mermaidWorkspaceDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get mermaidWorkspaceDefault;

  /// No description provided for @mermaidWorkspaceForest.
  ///
  /// In en, this message translates to:
  /// **'Forest'**
  String get mermaidWorkspaceForest;

  /// No description provided for @mermaidWorkspaceNeutral.
  ///
  /// In en, this message translates to:
  /// **'Neutral'**
  String get mermaidWorkspaceNeutral;

  /// No description provided for @mermaidWorkspaceDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get mermaidWorkspaceDark;

  /// No description provided for @mermaidWorkspaceLine.
  ///
  /// In en, this message translates to:
  /// **'Line'**
  String get mermaidWorkspaceLine;

  /// No description provided for @mermaidWorkspaceBar.
  ///
  /// In en, this message translates to:
  /// **'Bar'**
  String get mermaidWorkspaceBar;

  /// No description provided for @mermaidWorkspaceCommand.
  ///
  /// In en, this message translates to:
  /// **'Command'**
  String get mermaidWorkspaceCommand;

  /// No description provided for @mermaidWorkspaceProcessor.
  ///
  /// In en, this message translates to:
  /// **'Processor'**
  String get mermaidWorkspaceProcessor;

  /// No description provided for @mermaidWorkspaceReadmodel.
  ///
  /// In en, this message translates to:
  /// **'Readmodel'**
  String get mermaidWorkspaceReadmodel;

  /// No description provided for @systemNotificationsTitle.
  ///
  /// In en, this message translates to:
  /// **'System notifications'**
  String get systemNotificationsTitle;

  /// No description provided for @systemNotificationsDescription.
  ///
  /// In en, this message translates to:
  /// **'Use system alerts when Stroom is in the background or in-app notifications are off.'**
  String get systemNotificationsDescription;

  /// No description provided for @notificationInboxHeading.
  ///
  /// In en, this message translates to:
  /// **'Unread notifications'**
  String get notificationInboxHeading;

  /// No description provided for @notificationInboxRead.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get notificationInboxRead;

  /// No description provided for @notificationInboxReadAll.
  ///
  /// In en, this message translates to:
  /// **'Mark all read'**
  String get notificationInboxReadAll;

  /// No description provided for @notificationInboxOpenTask.
  ///
  /// In en, this message translates to:
  /// **'Open task'**
  String get notificationInboxOpenTask;

  /// No description provided for @notificationConversationReplySuccess.
  ///
  /// In en, this message translates to:
  /// **'Assistant replied'**
  String get notificationConversationReplySuccess;

  /// No description provided for @notificationConversationReplyFailed.
  ///
  /// In en, this message translates to:
  /// **'Reply failed'**
  String get notificationConversationReplyFailed;

  /// No description provided for @notificationInboxOpenConversation.
  ///
  /// In en, this message translates to:
  /// **'Open conversation'**
  String get notificationInboxOpenConversation;

  /// No description provided for @notificationInboxOpenResult.
  ///
  /// In en, this message translates to:
  /// **'Open result'**
  String get notificationInboxOpenResult;

  /// No description provided for @notificationInboxPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview flow'**
  String get notificationInboxPreview;

  /// No description provided for @notificationInboxNewItems.
  ///
  /// In en, this message translates to:
  /// **'New notifications'**
  String get notificationInboxNewItems;

  /// No description provided for @notificationSettingsInAppSection.
  ///
  /// In en, this message translates to:
  /// **'In-app notifications'**
  String get notificationSettingsInAppSection;

  /// No description provided for @notificationSettingsInAppTitle.
  ///
  /// In en, this message translates to:
  /// **'Show task updates in Stroom'**
  String get notificationSettingsInAppTitle;

  /// No description provided for @notificationSettingsInAppDescription.
  ///
  /// In en, this message translates to:
  /// **'Keep task updates in the app as an island, floating ball, and unread list.'**
  String get notificationSettingsInAppDescription;

  /// No description provided for @notificationReadArchiveTitle.
  ///
  /// In en, this message translates to:
  /// **'Read archive'**
  String get notificationReadArchiveTitle;

  /// No description provided for @notificationReadArchiveEmpty.
  ///
  /// In en, this message translates to:
  /// **'No read notifications yet.'**
  String get notificationReadArchiveEmpty;

  /// No description provided for @notificationReadArchiveClear.
  ///
  /// In en, this message translates to:
  /// **'Clear archive'**
  String get notificationReadArchiveClear;

  /// No description provided for @notificationReadArchiveClearTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear read archive?'**
  String get notificationReadArchiveClearTitle;

  /// No description provided for @notificationReadArchiveClearMessage.
  ///
  /// In en, this message translates to:
  /// **'This removes all saved read notification records.'**
  String get notificationReadArchiveClearMessage;

  /// No description provided for @notificationReadArchiveCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get notificationReadArchiveCancel;

  /// No description provided for @notificationReadArchiveTask.
  ///
  /// In en, this message translates to:
  /// **'Task'**
  String get notificationReadArchiveTask;

  /// No description provided for @notificationReadArchiveSynthesis.
  ///
  /// In en, this message translates to:
  /// **'Synthesis'**
  String get notificationReadArchiveSynthesis;

  /// No description provided for @notificationReadArchiveCatCatch.
  ///
  /// In en, this message translates to:
  /// **'CatCatch'**
  String get notificationReadArchiveCatCatch;

  /// No description provided for @notificationReadArchiveTaskFlow.
  ///
  /// In en, this message translates to:
  /// **'Task flow'**
  String get notificationReadArchiveTaskFlow;

  /// No description provided for @notificationReadArchiveConversation.
  ///
  /// In en, this message translates to:
  /// **'Conversation'**
  String get notificationReadArchiveConversation;

  /// No description provided for @notificationReadArchiveUnknown.
  ///
  /// In en, this message translates to:
  /// **'Notification'**
  String get notificationReadArchiveUnknown;

  /// No description provided for @notificationReadArchiveSucceeded.
  ///
  /// In en, this message translates to:
  /// **'Succeeded'**
  String get notificationReadArchiveSucceeded;

  /// No description provided for @notificationReadArchiveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get notificationReadArchiveFailed;

  /// No description provided for @notificationReadArchiveOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get notificationReadArchiveOpen;

  /// No description provided for @notificationReadArchiveOpenUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This notification is no longer available.'**
  String get notificationReadArchiveOpenUnavailable;

  /// No description provided for @notificationReadArchiveSavedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} saved notifications'**
  String notificationReadArchiveSavedCount(int count);

  /// No description provided for @notificationReadArchiveClearFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not clear the read archive. Please try again.'**
  String get notificationReadArchiveClearFailed;

  /// No description provided for @notificationActiveTaskCount.
  ///
  /// In en, this message translates to:
  /// **'{count} active tasks'**
  String notificationActiveTaskCount(int count);

  /// No description provided for @assistantMarketLocalTemplates.
  ///
  /// In en, this message translates to:
  /// **'Local templates'**
  String get assistantMarketLocalTemplates;

  /// No description provided for @assistantImportCurrentSkills.
  ///
  /// In en, this message translates to:
  /// **'Current skills'**
  String get assistantImportCurrentSkills;

  /// No description provided for @assistantImportNewSkills.
  ///
  /// In en, this message translates to:
  /// **'New skills'**
  String get assistantImportNewSkills;

  /// No description provided for @assistantImportNoSkills.
  ///
  /// In en, this message translates to:
  /// **'No skills'**
  String get assistantImportNoSkills;

  /// No description provided for @builtInPromptSearch.
  ///
  /// In en, this message translates to:
  /// **'Search built-in assistants'**
  String get builtInPromptSearch;

  /// No description provided for @builtInPromptCategoryAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get builtInPromptCategoryAll;

  /// No description provided for @builtInPromptCategoryProgramming.
  ///
  /// In en, this message translates to:
  /// **'Programming'**
  String get builtInPromptCategoryProgramming;

  /// No description provided for @builtInPromptCategoryLanguages.
  ///
  /// In en, this message translates to:
  /// **'Languages'**
  String get builtInPromptCategoryLanguages;

  /// No description provided for @builtInPromptCategoryWriting.
  ///
  /// In en, this message translates to:
  /// **'Writing'**
  String get builtInPromptCategoryWriting;

  /// No description provided for @builtInPromptCategoryLearning.
  ///
  /// In en, this message translates to:
  /// **'Learning'**
  String get builtInPromptCategoryLearning;

  /// No description provided for @builtInPromptAlreadyAdded.
  ///
  /// In en, this message translates to:
  /// **'Added'**
  String get builtInPromptAlreadyAdded;

  /// No description provided for @builtInPromptCreateCopy.
  ///
  /// In en, this message translates to:
  /// **'Create a copy'**
  String get builtInPromptCreateCopy;

  /// No description provided for @builtInPromptAddedSnackbar.
  ///
  /// In en, this message translates to:
  /// **'Added {name}'**
  String builtInPromptAddedSnackbar(Object name);

  /// No description provided for @builtInPromptAddFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not add assistant. Try again.'**
  String get builtInPromptAddFailed;

  /// No description provided for @chatAttachmentTrayExpand.
  ///
  /// In en, this message translates to:
  /// **'Expand attachments'**
  String get chatAttachmentTrayExpand;

  /// No description provided for @chatAttachmentTrayCollapse.
  ///
  /// In en, this message translates to:
  /// **'Collapse attachments'**
  String get chatAttachmentTrayCollapse;

  /// No description provided for @chatAttachmentTrayImageCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} image} other{{count} images}}'**
  String chatAttachmentTrayImageCount(num count);

  /// No description provided for @chatAttachmentTrayVideoCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} video} other{{count} videos}}'**
  String chatAttachmentTrayVideoCount(num count);

  /// No description provided for @chatAttachmentTrayAudioCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} audio file} other{{count} audio files}}'**
  String chatAttachmentTrayAudioCount(num count);

  /// No description provided for @chatAttachmentTrayFileCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} file} other{{count} files}}'**
  String chatAttachmentTrayFileCount(num count);

  /// No description provided for @chatAttachmentTraySelected.
  ///
  /// In en, this message translates to:
  /// **'Selected attachments · {count}'**
  String chatAttachmentTraySelected(Object count);

  /// No description provided for @chatAttachmentDetails.
  ///
  /// In en, this message translates to:
  /// **'Attachment details'**
  String get chatAttachmentDetails;

  /// No description provided for @chatSelectText.
  ///
  /// In en, this message translates to:
  /// **'Select text'**
  String get chatSelectText;

  /// No description provided for @chatToolRead.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get chatToolRead;

  /// No description provided for @chatToolWrite.
  ///
  /// In en, this message translates to:
  /// **'Write'**
  String get chatToolWrite;

  /// No description provided for @chatToolRun.
  ///
  /// In en, this message translates to:
  /// **'Run'**
  String get chatToolRun;

  /// No description provided for @chatToolFetch.
  ///
  /// In en, this message translates to:
  /// **'Fetch'**
  String get chatToolFetch;

  /// No description provided for @chatToolUpdateTasks.
  ///
  /// In en, this message translates to:
  /// **'Update tasks'**
  String get chatToolUpdateTasks;

  /// No description provided for @chatToolViewTasks.
  ///
  /// In en, this message translates to:
  /// **'View tasks'**
  String get chatToolViewTasks;

  /// No description provided for @chatTurnSteps.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 step} other{{count} steps}}'**
  String chatTurnSteps(int count);

  /// No description provided for @chatTurnTokens.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{value} token} other{{value} tokens}}'**
  String chatTurnTokens(int count, String value);

  /// No description provided for @chatTurnToolCalls.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 tool call} other{{count} tool calls}}'**
  String chatTurnToolCalls(int count);

  /// No description provided for @chatTurnMessages.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 message} other{{count} messages}}'**
  String chatTurnMessages(int count);

  /// No description provided for @chatTurnThoughts.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 thought} other{{count} thoughts}}'**
  String chatTurnThoughts(int count);

  /// No description provided for @chatFavorites.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get chatFavorites;

  /// No description provided for @chatNoFavorites.
  ///
  /// In en, this message translates to:
  /// **'No favorites yet. Star a model to add it here.'**
  String get chatNoFavorites;

  /// No description provided for @chatAllProviders.
  ///
  /// In en, this message translates to:
  /// **'All providers'**
  String get chatAllProviders;

  /// No description provided for @chatAssistants.
  ///
  /// In en, this message translates to:
  /// **'Assistants'**
  String get chatAssistants;

  /// No description provided for @chatTopics.
  ///
  /// In en, this message translates to:
  /// **'Topics'**
  String get chatTopics;

  /// No description provided for @chatManageTopics.
  ///
  /// In en, this message translates to:
  /// **'Manage topics'**
  String get chatManageTopics;

  /// No description provided for @chatAddMenu.
  ///
  /// In en, this message translates to:
  /// **'Attachments and settings'**
  String get chatAddMenu;

  /// No description provided for @chatTopicsPinned.
  ///
  /// In en, this message translates to:
  /// **'Pinned'**
  String get chatTopicsPinned;

  /// No description provided for @chatTopicsToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get chatTopicsToday;

  /// No description provided for @chatTopicsYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get chatTopicsYesterday;

  /// No description provided for @chatAssistantRail.
  ///
  /// In en, this message translates to:
  /// **'Assistant sidebar'**
  String get chatAssistantRail;

  /// No description provided for @chatAssistantNames.
  ///
  /// In en, this message translates to:
  /// **'Assistant names'**
  String get chatAssistantNames;

  /// No description provided for @chatDraftUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Conversation unavailable. Copy your text before closing.'**
  String get chatDraftUnavailable;

  /// No description provided for @chatSkills.
  ///
  /// In en, this message translates to:
  /// **'Skills'**
  String get chatSkills;

  /// No description provided for @chatSkillsClear.
  ///
  /// In en, this message translates to:
  /// **'Clear selected skills'**
  String get chatSkillsClear;

  /// No description provided for @skillPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose skills'**
  String get skillPickerTitle;

  /// No description provided for @skillPickerSearch.
  ///
  /// In en, this message translates to:
  /// **'Search skills'**
  String get skillPickerSearch;

  /// No description provided for @chatReferenceSearch.
  ///
  /// In en, this message translates to:
  /// **'Search skills or tools'**
  String get chatReferenceSearch;

  /// No description provided for @chatReferenceNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No matching skills or tools.'**
  String get chatReferenceNoMatches;

  /// No description provided for @skillPickerSelected.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String skillPickerSelected(int count);

  /// No description provided for @skillPickerNew.
  ///
  /// In en, this message translates to:
  /// **'New skill'**
  String get skillPickerNew;

  /// No description provided for @skillPickerManage.
  ///
  /// In en, this message translates to:
  /// **'Manage skills'**
  String get skillPickerManage;

  /// No description provided for @skillPickerEmpty.
  ///
  /// In en, this message translates to:
  /// **'No skills yet. Create one to get started.'**
  String get skillPickerEmpty;

  /// No description provided for @skillPickerNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No matching skills.'**
  String get skillPickerNoMatches;

  /// No description provided for @skillNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get skillNameLabel;

  /// No description provided for @skillDescriptionLabel.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get skillDescriptionLabel;

  /// No description provided for @skillDescriptionRequired.
  ///
  /// In en, this message translates to:
  /// **'A description is required.'**
  String get skillDescriptionRequired;

  /// No description provided for @skillInstructionsLabel.
  ///
  /// In en, this message translates to:
  /// **'Instructions'**
  String get skillInstructionsLabel;

  /// No description provided for @skillCreateAction.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get skillCreateAction;

  /// No description provided for @skillPickerOptions.
  ///
  /// In en, this message translates to:
  /// **'Skill options'**
  String get skillPickerOptions;

  /// No description provided for @skillPickerCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get skillPickerCancel;

  /// No description provided for @skillPickerDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get skillPickerDone;

  /// No description provided for @skillEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit skill'**
  String get skillEditTitle;

  /// No description provided for @skillSaveAction.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get skillSaveAction;

  /// No description provided for @skillRevision.
  ///
  /// In en, this message translates to:
  /// **'Revision {revision}'**
  String skillRevision(int revision);

  /// No description provided for @skillDuplicateAction.
  ///
  /// In en, this message translates to:
  /// **'Duplicate'**
  String get skillDuplicateAction;

  /// No description provided for @skillPickerMissingHelp.
  ///
  /// In en, this message translates to:
  /// **'This skill is unavailable in the local library.'**
  String get skillPickerMissingHelp;

  /// No description provided for @skillUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable skill: {id}'**
  String skillUnavailable(String id);

  /// No description provided for @skillImportAction.
  ///
  /// In en, this message translates to:
  /// **'Import skill'**
  String get skillImportAction;

  /// No description provided for @skillImportPreviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Review skill import'**
  String get skillImportPreviewTitle;

  /// No description provided for @skillImportConflict.
  ///
  /// In en, this message translates to:
  /// **'A skill named \"{name}\" already exists.'**
  String skillImportConflict(String name);

  /// No description provided for @skillImportCopyAction.
  ///
  /// In en, this message translates to:
  /// **'Import as a copy'**
  String get skillImportCopyAction;

  /// No description provided for @skillImportReplaceAction.
  ///
  /// In en, this message translates to:
  /// **'Replace existing skill'**
  String get skillImportReplaceAction;

  /// No description provided for @skillExportAction.
  ///
  /// In en, this message translates to:
  /// **'Export SKILL.md'**
  String get skillExportAction;

  /// No description provided for @skillDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete skill'**
  String get skillDeleteTitle;

  /// No description provided for @skillDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete \"{name}\"?'**
  String skillDeleteConfirm(String name);

  /// No description provided for @skillDeleteReferenced.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" is used by these assistants:'**
  String skillDeleteReferenced(String name);

  /// No description provided for @skillDeleteUnlinkNotice.
  ///
  /// In en, this message translates to:
  /// **'Deleting leaves an unavailable skill reference in each listed assistant.'**
  String get skillDeleteUnlinkNotice;

  /// No description provided for @skillDeleteAction.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get skillDeleteAction;

  /// No description provided for @skillBackupSafetyNotice.
  ///
  /// In en, this message translates to:
  /// **'A backup is saved before this change.'**
  String get skillBackupSafetyNotice;

  /// No description provided for @skillRestoreTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore skill library'**
  String get skillRestoreTitle;

  /// No description provided for @skillRestoreConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm restore'**
  String get skillRestoreConfirmTitle;

  /// No description provided for @skillRestoreConfirm.
  ///
  /// In en, this message translates to:
  /// **'Replace the current library with {count} skills from this backup?'**
  String skillRestoreConfirm(int count);

  /// No description provided for @skillNoBackup.
  ///
  /// In en, this message translates to:
  /// **'No skill library backups are available.'**
  String get skillNoBackup;

  /// No description provided for @skillBackupEntry.
  ///
  /// In en, this message translates to:
  /// **'Backup {index}'**
  String skillBackupEntry(int index);

  /// No description provided for @skillOperationFailed.
  ///
  /// In en, this message translates to:
  /// **'Skill operation failed'**
  String get skillOperationFailed;

  /// No description provided for @assistantSkillsTitle.
  ///
  /// In en, this message translates to:
  /// **'Skills'**
  String get assistantSkillsTitle;

  /// No description provided for @assistantCapabilitiesTitle.
  ///
  /// In en, this message translates to:
  /// **'Capabilities'**
  String get assistantCapabilitiesTitle;

  /// No description provided for @assistantSelectedSkillCount.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String assistantSelectedSkillCount(String count);

  /// No description provided for @chatSkillsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Selected skills are no longer available to this assistant.'**
  String get chatSkillsUnavailable;

  /// No description provided for @chatSkillsFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the selected skills. Your draft is still here.'**
  String get chatSkillsFailed;

  /// No description provided for @chatSkillsTooLong.
  ///
  /// In en, this message translates to:
  /// **'Selected skills exceed the request size limit.'**
  String get chatSkillsTooLong;

  /// No description provided for @chatSkillsSizeEstimate.
  ///
  /// In en, this message translates to:
  /// **'~{count} characters'**
  String chatSkillsSizeEstimate(int count);

  /// No description provided for @temporaryConversationRetention.
  ///
  /// In en, this message translates to:
  /// **'Temporary chat retention'**
  String get temporaryConversationRetention;

  /// No description provided for @temporaryConversationRetentionDescription.
  ///
  /// In en, this message translates to:
  /// **'Temporary chats show a timer capsule as soon as they are enabled. The countdown starts only after you leave the conversation; it is deleted when time runs out.'**
  String get temporaryConversationRetentionDescription;

  /// No description provided for @temporaryConversationRetentionPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Temporary chat retention'**
  String get temporaryConversationRetentionPickerTitle;

  /// No description provided for @temporaryConversationRetentionResumeDescription.
  ///
  /// In en, this message translates to:
  /// **'Returning to a temporary chat pauses the countdown. It resumes with this duration the next time you leave.'**
  String get temporaryConversationRetentionResumeDescription;

  /// No description provided for @temporaryConversationDuration5Minutes.
  ///
  /// In en, this message translates to:
  /// **'5 minutes'**
  String get temporaryConversationDuration5Minutes;

  /// No description provided for @temporaryConversationDuration15Minutes.
  ///
  /// In en, this message translates to:
  /// **'15 minutes'**
  String get temporaryConversationDuration15Minutes;

  /// No description provided for @temporaryConversationDuration30Minutes.
  ///
  /// In en, this message translates to:
  /// **'30 minutes'**
  String get temporaryConversationDuration30Minutes;

  /// No description provided for @temporaryConversationDuration1Hour.
  ///
  /// In en, this message translates to:
  /// **'1 hour'**
  String get temporaryConversationDuration1Hour;

  /// No description provided for @temporaryConversationDuration24Hours.
  ///
  /// In en, this message translates to:
  /// **'24 hours'**
  String get temporaryConversationDuration24Hours;

  /// No description provided for @settingsSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search settings'**
  String get settingsSearchHint;

  /// No description provided for @capabilitiesSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Capabilities'**
  String get capabilitiesSettingsTitle;

  /// No description provided for @settingsGroupGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get settingsGroupGeneral;

  /// No description provided for @settingsGroupModelConversation.
  ///
  /// In en, this message translates to:
  /// **'Models & Conversation'**
  String get settingsGroupModelConversation;

  /// No description provided for @settingsGroupDataApp.
  ///
  /// In en, this message translates to:
  /// **'Data & App'**
  String get settingsGroupDataApp;

  /// No description provided for @settingsDestinationNotificationsBackground.
  ///
  /// In en, this message translates to:
  /// **'Notifications & Background'**
  String get settingsDestinationNotificationsBackground;

  /// No description provided for @settingsDestinationProviderSettings.
  ///
  /// In en, this message translates to:
  /// **'Provider Settings'**
  String get settingsDestinationProviderSettings;

  /// No description provided for @settingsDestinationSystemAssistantContext.
  ///
  /// In en, this message translates to:
  /// **'System Assistant & Context'**
  String get settingsDestinationSystemAssistantContext;

  /// No description provided for @settingsDestinationDataPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Data & Privacy'**
  String get settingsDestinationDataPrivacy;

  /// No description provided for @settingsDestinationAbout.
  ///
  /// In en, this message translates to:
  /// **'About Stroom'**
  String get settingsDestinationAbout;

  /// No description provided for @providerSearchServicesAndTools.
  ///
  /// In en, this message translates to:
  /// **'Search services and tools'**
  String get providerSearchServicesAndTools;

  /// No description provided for @providerClearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get providerClearSearch;

  /// No description provided for @providerManageGroups.
  ///
  /// In en, this message translates to:
  /// **'Manage groups'**
  String get providerManageGroups;

  /// No description provided for @providerSearchGroupSummary.
  ///
  /// In en, this message translates to:
  /// **'{count} tools · web search and search services'**
  String providerSearchGroupSummary(int count);

  /// No description provided for @providerMcpGroupSummary.
  ///
  /// In en, this message translates to:
  /// **'{count} services'**
  String providerMcpGroupSummary(int count);

  /// No description provided for @providerTodoToolTitle.
  ///
  /// In en, this message translates to:
  /// **'To-do'**
  String get providerTodoToolTitle;

  /// No description provided for @capabilitiesPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Capabilities'**
  String get capabilitiesPageTitle;

  /// No description provided for @capabilitiesSkillsTab.
  ///
  /// In en, this message translates to:
  /// **'Skills'**
  String get capabilitiesSkillsTab;

  /// No description provided for @capabilitiesToolsTab.
  ///
  /// In en, this message translates to:
  /// **'Tools'**
  String get capabilitiesToolsTab;

  /// No description provided for @capabilitiesBuiltInSection.
  ///
  /// In en, this message translates to:
  /// **'Built-in skills'**
  String get capabilitiesBuiltInSection;

  /// No description provided for @capabilitiesMySkillsSection.
  ///
  /// In en, this message translates to:
  /// **'My skills'**
  String get capabilitiesMySkillsSection;

  /// No description provided for @capabilitiesGlobalSkills.
  ///
  /// In en, this message translates to:
  /// **'Skills enabled globally'**
  String get capabilitiesGlobalSkills;

  /// No description provided for @capabilitiesNewSkillsDefaultAll.
  ///
  /// In en, this message translates to:
  /// **'New skills are enabled for all assistants by default.'**
  String get capabilitiesNewSkillsDefaultAll;

  /// No description provided for @capabilitiesIntelligentUiDescription.
  ///
  /// In en, this message translates to:
  /// **'Create interactive charts, forms and demos on demand.'**
  String get capabilitiesIntelligentUiDescription;

  /// No description provided for @capabilitiesAllAssistants.
  ///
  /// In en, this message translates to:
  /// **'Available to all assistants'**
  String get capabilitiesAllAssistants;

  /// No description provided for @capabilitiesManageAssistants.
  ///
  /// In en, this message translates to:
  /// **'Manage assistant permissions'**
  String get capabilitiesManageAssistants;

  /// No description provided for @capabilitiesAssistantAccessSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Follow global permissions unless disabled here.'**
  String get capabilitiesAssistantAccessSubtitle;

  /// No description provided for @capabilitiesMcpServices.
  ///
  /// In en, this message translates to:
  /// **'Services'**
  String get capabilitiesMcpServices;

  /// No description provided for @capabilitiesRestoreGlobal.
  ///
  /// In en, this message translates to:
  /// **'Restore global settings'**
  String get capabilitiesRestoreGlobal;

  /// No description provided for @capabilitiesResetAssistant.
  ///
  /// In en, this message translates to:
  /// **'Restore assistant defaults'**
  String get capabilitiesResetAssistant;

  /// No description provided for @capabilitiesAssistantUsage.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{no assistants} one{1 assistant} other{{count} assistants}}'**
  String capabilitiesAssistantUsage(int count);

  /// No description provided for @capabilitiesAssistantScope.
  ///
  /// In en, this message translates to:
  /// **'Assistant scope'**
  String get capabilitiesAssistantScope;

  /// No description provided for @capabilitiesAssistantFollowGlobal.
  ///
  /// In en, this message translates to:
  /// **'Follows global settings'**
  String get capabilitiesAssistantFollowGlobal;

  /// No description provided for @capabilitiesAssistantEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled for this assistant'**
  String get capabilitiesAssistantEnabled;

  /// No description provided for @capabilitiesAssistantDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled for this assistant'**
  String get capabilitiesAssistantDisabled;

  /// No description provided for @capabilitiesDisabledGlobally.
  ///
  /// In en, this message translates to:
  /// **'Disabled globally'**
  String get capabilitiesDisabledGlobally;

  /// No description provided for @skillLoadedLabel.
  ///
  /// In en, this message translates to:
  /// **'Loaded skill · {name}'**
  String skillLoadedLabel(String name);

  /// No description provided for @skillFailedLabel.
  ///
  /// In en, this message translates to:
  /// **'Skill loading failed · {name}'**
  String skillFailedLabel(String name);

  /// No description provided for @chatJumpTitle.
  ///
  /// In en, this message translates to:
  /// **'Jump'**
  String get chatJumpTitle;

  /// No description provided for @chatJumpMessages.
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get chatJumpMessages;

  /// No description provided for @chatJumpParagraphs.
  ///
  /// In en, this message translates to:
  /// **'Headings'**
  String get chatJumpParagraphs;

  /// No description provided for @chatJumpNoHeadings.
  ///
  /// In en, this message translates to:
  /// **'This message has no headings'**
  String get chatJumpNoHeadings;

  /// No description provided for @chatJumpAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get chatJumpAll;

  /// No description provided for @chatJumpUser.
  ///
  /// In en, this message translates to:
  /// **'User'**
  String get chatJumpUser;

  /// No description provided for @chatJumpAssistant.
  ///
  /// In en, this message translates to:
  /// **'Assistant'**
  String get chatJumpAssistant;

  /// No description provided for @chatJumpFirst.
  ///
  /// In en, this message translates to:
  /// **'First message'**
  String get chatJumpFirst;

  /// Jump to the start of the selected message.
  ///
  /// In en, this message translates to:
  /// **'Message start'**
  String get chatJumpMessageStart;

  /// No description provided for @chatJumpPrevious.
  ///
  /// In en, this message translates to:
  /// **'Previous message'**
  String get chatJumpPrevious;

  /// No description provided for @chatJumpNext.
  ///
  /// In en, this message translates to:
  /// **'Next message'**
  String get chatJumpNext;

  /// No description provided for @chatJumpLast.
  ///
  /// In en, this message translates to:
  /// **'Last message'**
  String get chatJumpLast;

  /// No description provided for @chatJumpLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load message history. Try again.'**
  String get chatJumpLoadFailed;

  /// No description provided for @chatNoTextMessage.
  ///
  /// In en, this message translates to:
  /// **'No text'**
  String get chatNoTextMessage;

  /// No description provided for @homeToolsGridView.
  ///
  /// In en, this message translates to:
  /// **'Grid view'**
  String get homeToolsGridView;

  /// No description provided for @homeToolsListView.
  ///
  /// In en, this message translates to:
  /// **'List view'**
  String get homeToolsListView;

  /// No description provided for @homeOcrDescription.
  ///
  /// In en, this message translates to:
  /// **'Read text from photos and scans'**
  String get homeOcrDescription;

  /// No description provided for @homeAsrDescription.
  ///
  /// In en, this message translates to:
  /// **'Transcribe audio recordings'**
  String get homeAsrDescription;

  /// No description provided for @homeWebDownloadDescription.
  ///
  /// In en, this message translates to:
  /// **'Download video or audio from a web page'**
  String get homeWebDownloadDescription;

  /// No description provided for @homeAudioSeparationDescription.
  ///
  /// In en, this message translates to:
  /// **'Extract the soundtrack from a video'**
  String get homeAudioSeparationDescription;

  /// No description provided for @homeTtsDescription.
  ///
  /// In en, this message translates to:
  /// **'Read written text aloud'**
  String get homeTtsDescription;

  /// No description provided for @homeChartsDescription.
  ///
  /// In en, this message translates to:
  /// **'Build diagrams with Mermaid'**
  String get homeChartsDescription;

  /// No description provided for @homeMathDescription.
  ///
  /// In en, this message translates to:
  /// **'Plot functions on a graph'**
  String get homeMathDescription;

  /// No description provided for @homeAnkiDescription.
  ///
  /// In en, this message translates to:
  /// **'Review cards with spaced repetition'**
  String get homeAnkiDescription;

  /// No description provided for @cameraCaptureSettings.
  ///
  /// In en, this message translates to:
  /// **'Photo capture'**
  String get cameraCaptureSettings;

  /// No description provided for @cameraCaptureStroom.
  ///
  /// In en, this message translates to:
  /// **'Stroom camera'**
  String get cameraCaptureStroom;

  /// No description provided for @cameraCaptureStroomDescription.
  ///
  /// In en, this message translates to:
  /// **'Capture inside the current screen'**
  String get cameraCaptureStroomDescription;

  /// No description provided for @cameraCaptureSystem.
  ///
  /// In en, this message translates to:
  /// **'System camera'**
  String get cameraCaptureSystem;

  /// No description provided for @cameraCaptureSystemDescription.
  ///
  /// In en, this message translates to:
  /// **'Open the camera app on your device'**
  String get cameraCaptureSystemDescription;

  /// No description provided for @cameraCaptureAppliesTo.
  ///
  /// In en, this message translates to:
  /// **'This choice applies to chat, Gallery, and text recognition.'**
  String get cameraCaptureAppliesTo;

  /// No description provided for @inlineCameraUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Camera unavailable'**
  String get inlineCameraUnavailable;

  /// No description provided for @inlineCameraOpenSystem.
  ///
  /// In en, this message translates to:
  /// **'Open system camera'**
  String get inlineCameraOpenSystem;

  /// No description provided for @inlineCameraFlash.
  ///
  /// In en, this message translates to:
  /// **'Flash'**
  String get inlineCameraFlash;

  /// No description provided for @inlineCameraSwitch.
  ///
  /// In en, this message translates to:
  /// **'Switch camera'**
  String get inlineCameraSwitch;

  /// No description provided for @inlineCameraCloseOptions.
  ///
  /// In en, this message translates to:
  /// **'Close camera options'**
  String get inlineCameraCloseOptions;

  /// No description provided for @inlineCameraBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get inlineCameraBack;

  /// No description provided for @inlineCameraTakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get inlineCameraTakePhoto;

  /// No description provided for @inlineCameraMoreOptions.
  ///
  /// In en, this message translates to:
  /// **'More camera options'**
  String get inlineCameraMoreOptions;

  /// No description provided for @cameraCaptureSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save camera preference.'**
  String get cameraCaptureSaveFailed;

  /// No description provided for @assistantRemoteCatalogTitle.
  ///
  /// In en, this message translates to:
  /// **'Connect remote assistants'**
  String get assistantRemoteCatalogTitle;

  /// No description provided for @assistantImportDirectFileTitle.
  ///
  /// In en, this message translates to:
  /// **'Import assistant file'**
  String get assistantImportDirectFileTitle;

  /// No description provided for @assistantImportDirectFileUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'Assistant file URL'**
  String get assistantImportDirectFileUrlLabel;

  /// No description provided for @assistantImportDirectFileAction.
  ///
  /// In en, this message translates to:
  /// **'Import file'**
  String get assistantImportDirectFileAction;

  /// No description provided for @assistantRemoteCatalogUrlHint.
  ///
  /// In en, this message translates to:
  /// **'https://…/catalog.json'**
  String get assistantRemoteCatalogUrlHint;

  /// No description provided for @assistantImportDirectFileUrlHint.
  ///
  /// In en, this message translates to:
  /// **'https://…/assistant.json'**
  String get assistantImportDirectFileUrlHint;

  /// No description provided for @assistantImportUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'Catalog or assistant file URL'**
  String get assistantImportUrlLabel;

  /// No description provided for @assistantImportAutomaticUpdates.
  ///
  /// In en, this message translates to:
  /// **'Automatic updates'**
  String get assistantImportAutomaticUpdates;

  /// No description provided for @assistantImportAutomaticUpdatesHint.
  ///
  /// In en, this message translates to:
  /// **'Check for updates to imported assistants.'**
  String get assistantImportAutomaticUpdatesHint;

  /// No description provided for @assistantUpdateSubscription.
  ///
  /// In en, this message translates to:
  /// **'Subscribe to assistant updates'**
  String get assistantUpdateSubscription;

  /// No description provided for @assistantCheckForUpdates.
  ///
  /// In en, this message translates to:
  /// **'Check for updates'**
  String get assistantCheckForUpdates;

  /// No description provided for @assistantRestorePreviousVersion.
  ///
  /// In en, this message translates to:
  /// **'Restore previous version'**
  String get assistantRestorePreviousVersion;

  /// No description provided for @assistantUpdatePreferenceSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save update preference'**
  String get assistantUpdatePreferenceSaveFailed;

  /// No description provided for @assistantRestoreSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the restored assistant version'**
  String get assistantRestoreSaveFailed;

  /// No description provided for @assistantPreviousVersionRestored.
  ///
  /// In en, this message translates to:
  /// **'Previous version restored'**
  String get assistantPreviousVersionRestored;

  /// No description provided for @assistantImportSafetyReview.
  ///
  /// In en, this message translates to:
  /// **'Safety review'**
  String get assistantImportSafetyReview;

  /// No description provided for @assistantImportSafetyReviewHint.
  ///
  /// In en, this message translates to:
  /// **'Review prompts with the configured model; API usage may apply.'**
  String get assistantImportSafetyReviewHint;

  /// No description provided for @assistantImportFileSection.
  ///
  /// In en, this message translates to:
  /// **'Direct assistant file URL'**
  String get assistantImportFileSection;

  /// No description provided for @assistantImportLoadCatalog.
  ///
  /// In en, this message translates to:
  /// **'Read catalog'**
  String get assistantImportLoadCatalog;

  /// No description provided for @assistantImportFileAction.
  ///
  /// In en, this message translates to:
  /// **'Import assistant file'**
  String get assistantImportFileAction;

  /// No description provided for @assistantGoToChat.
  ///
  /// In en, this message translates to:
  /// **'Go to chat'**
  String get assistantGoToChat;

  /// No description provided for @assistantMarketAdded.
  ///
  /// In en, this message translates to:
  /// **'Assistant added'**
  String get assistantMarketAdded;

  /// No description provided for @assistantMarketGoToChat.
  ///
  /// In en, this message translates to:
  /// **'Go to chat'**
  String get assistantMarketGoToChat;

  /// No description provided for @assistantMarketRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get assistantMarketRetry;

  /// No description provided for @assistantMarketSearchOfficial.
  ///
  /// In en, this message translates to:
  /// **'Search official assistants'**
  String get assistantMarketSearchOfficial;

  /// No description provided for @assistantMarketRefreshCatalog.
  ///
  /// In en, this message translates to:
  /// **'Refresh catalog'**
  String get assistantMarketRefreshCatalog;

  /// No description provided for @assistantMarketUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Official assistants are unavailable'**
  String get assistantMarketUnavailable;

  /// No description provided for @assistantMarketNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No matching assistants'**
  String get assistantMarketNoMatches;

  /// No description provided for @assistantMarketPromptPreview.
  ///
  /// In en, this message translates to:
  /// **'Prompt preview'**
  String get assistantMarketPromptPreview;

  /// No description provided for @assistantMarketAddAssistant.
  ///
  /// In en, this message translates to:
  /// **'Add assistant'**
  String get assistantMarketAddAssistant;

  /// No description provided for @assistantImportPasteLink.
  ///
  /// In en, this message translates to:
  /// **'Paste link'**
  String get assistantImportPasteLink;

  /// No description provided for @assistantImportPasteHelp.
  ///
  /// In en, this message translates to:
  /// **'Paste one assistant HTTPS link, then preview it before adding.'**
  String get assistantImportPasteHelp;

  /// No description provided for @assistantImportWebLimit.
  ///
  /// In en, this message translates to:
  /// **'The web app supports the official catalog only. Direct links are available on desktop and mobile.'**
  String get assistantImportWebLimit;

  /// No description provided for @assistantImportPreviewAssistant.
  ///
  /// In en, this message translates to:
  /// **'Preview assistant'**
  String get assistantImportPreviewAssistant;

  /// No description provided for @assistantImportAlreadyCurrent.
  ///
  /// In en, this message translates to:
  /// **'This assistant is already at this version or newer.'**
  String get assistantImportAlreadyCurrent;

  /// No description provided for @assistantImportReviewUpdate.
  ///
  /// In en, this message translates to:
  /// **'Review assistant update'**
  String get assistantImportReviewUpdate;

  /// No description provided for @assistantImportCurrentPrompt.
  ///
  /// In en, this message translates to:
  /// **'Current prompt'**
  String get assistantImportCurrentPrompt;

  /// No description provided for @assistantImportNewPrompt.
  ///
  /// In en, this message translates to:
  /// **'New prompt'**
  String get assistantImportNewPrompt;

  /// No description provided for @assistantImportUpdateAction.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get assistantImportUpdateAction;

  /// No description provided for @assistantImportUpdateFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not update assistant. Try again.'**
  String get assistantImportUpdateFailed;

  /// No description provided for @assistantImportAdded.
  ///
  /// In en, this message translates to:
  /// **'Assistant added'**
  String get assistantImportAdded;

  /// No description provided for @assistantImportFormatGuide.
  ///
  /// In en, this message translates to:
  /// **'View file format example'**
  String get assistantImportFormatGuide;

  /// No description provided for @assistantImportFormatTitle.
  ///
  /// In en, this message translates to:
  /// **'Assistant file format'**
  String get assistantImportFormatTitle;

  /// No description provided for @assistantImportStep1Title.
  ///
  /// In en, this message translates to:
  /// **'Create the assistant file'**
  String get assistantImportStep1Title;

  /// No description provided for @assistantImportStep1Description.
  ///
  /// In en, this message translates to:
  /// **'Create one Markdown file for each assistant.'**
  String get assistantImportStep1Description;

  /// No description provided for @assistantImportStep2Title.
  ///
  /// In en, this message translates to:
  /// **'Publish the HTTPS link'**
  String get assistantImportStep2Title;

  /// No description provided for @assistantImportStep2Description.
  ///
  /// In en, this message translates to:
  /// **'Use a public HTTPS URL that opens directly to the file contents.'**
  String get assistantImportStep2Description;

  /// No description provided for @assistantImportStep3Title.
  ///
  /// In en, this message translates to:
  /// **'Publish an update'**
  String get assistantImportStep3Title;

  /// No description provided for @assistantImportStep3Description.
  ///
  /// In en, this message translates to:
  /// **'Keep the URL and id stable. Increase version when you publish a change.'**
  String get assistantImportStep3Description;

  /// No description provided for @assistantImportExampleCopied.
  ///
  /// In en, this message translates to:
  /// **'Example copied'**
  String get assistantImportExampleCopied;

  /// No description provided for @assistantImportCopyExample.
  ///
  /// In en, this message translates to:
  /// **'Copy example'**
  String get assistantImportCopyExample;

  /// No description provided for @assistantImportFullPrompt.
  ///
  /// In en, this message translates to:
  /// **'Full prompt'**
  String get assistantImportFullPrompt;

  /// No description provided for @assistantImportSeeFullPrompt.
  ///
  /// In en, this message translates to:
  /// **'See full prompt'**
  String get assistantImportSeeFullPrompt;

  /// No description provided for @assistantImportSkillsLabel.
  ///
  /// In en, this message translates to:
  /// **'Skills'**
  String get assistantImportSkillsLabel;

  /// No description provided for @assistantImportSubscribeTitle.
  ///
  /// In en, this message translates to:
  /// **'Subscribe to assistant updates'**
  String get assistantImportSubscribeTitle;

  /// No description provided for @assistantImportSubscribeDescription.
  ///
  /// In en, this message translates to:
  /// **'Notify me when a new version is available; I will confirm updates.'**
  String get assistantImportSubscribeDescription;

  /// No description provided for @assistantMarketCachedFailure.
  ///
  /// In en, this message translates to:
  /// **'Showing the cached catalog; refresh failed.'**
  String get assistantMarketCachedFailure;

  /// No description provided for @llmCliLogin.
  ///
  /// In en, this message translates to:
  /// **'Sign in with browser'**
  String get llmCliLogin;

  /// No description provided for @llmWebsiteImportGuide.
  ///
  /// In en, this message translates to:
  /// **'Sign in with the built-in browser and check the account. If Import is available, use it and save here. You can also enter credentials manually.'**
  String get llmWebsiteImportGuide;

  /// No description provided for @llmWebsiteImported.
  ///
  /// In en, this message translates to:
  /// **'Sign-in details imported. Check the account and save.'**
  String get llmWebsiteImported;

  /// No description provided for @llmWebsiteManualReturn.
  ///
  /// In en, this message translates to:
  /// **'After signing in, return here to enter your credentials manually and save.'**
  String get llmWebsiteManualReturn;

  /// No description provided for @llmAccountAuthSource.
  ///
  /// In en, this message translates to:
  /// **'Authentication source: {source}'**
  String llmAccountAuthSource(Object source);

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'AWS Credentials JSON'**
  String get llmAccountUiAWSCredentials;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Authentication method'**
  String get llmAccountUiAuthenticationMethod;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Check Zed Keychain?'**
  String get llmAccountUiCheckZed;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Credentials not imported. The keychain item might have been changed, access was denied, or secure storage is unavailable.'**
  String get llmAccountUiCredentialsNot;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Credentials'**
  String get llmAccountUiCredentialsText;

  /// No description provided for @llmChangeProvider.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get llmChangeProvider;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Legacy OAuth (not supported)'**
  String get llmAccountUiLegacyOAuth;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Log in to Trae SOLO within Stroom'**
  String get llmAccountUiLogIn;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Login callbacks are only received locally and written to the secure credential store; no callback addresses or browsing history are saved.'**
  String get llmAccountUiLoginCallbacks;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Login Meta Muse Code'**
  String get llmAccountUiLoginMeta;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Login to Kimi Code CLI'**
  String get llmAccountUiLoginTo;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Login to Kilo Code'**
  String get llmAccountUiLoginToKilo;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Meta Muse OAuth only opens the model directory obtained by the subscription account from the API.'**
  String get llmAccountUiMetaMuseOAuth;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Please enter your credentials.'**
  String get llmAccountUiPleaseEnterYourCredentials;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'provider'**
  String get llmAccountUiProviderText;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Qoder OAuth requires the service administrator to provide the complete OAuth authorize, token, user-info URL, and client credentials. Only the DashScope API key and sensitive OAuth credentials are saved in platform secure storage after authorization; browser cookies are not used. Refresh grant is not defined upstream; please reauthorize if credentials expire.'**
  String get llmAccountUiQoderOAuth;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Re-authentication required'**
  String get llmAccountUiReAuthentication;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Reauthenticate the standalone CLI login configuration for this account.'**
  String get llmAccountUiReauthenticateThe;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Service provider default'**
  String get llmAccountUiServiceProvider;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'This authentication method does not require entering credentials'**
  String get llmAccountUiThisAuthentication;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Upstream authentication failed'**
  String get llmAccountUiUpstreamAuthentication;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'xAI OAuth only opens the model directory obtained by the account from the API.'**
  String get llmAccountUiXAIOAuth;

  /// No description provided for @llmAmazonQOAuthPrerequisites.
  ///
  /// In en, this message translates to:
  /// **'Import AWS Builder ID OAuth credential JSON with a refresh_token; access_token, clientId, and clientSecret are optional. If client credentials are missing, Stroom registers a client through AWS OIDC to refresh the token. Tokens go directly to secure storage; browser cookies are not read. Supported regions: us-east-1 and eu-central-1.'**
  String get llmAmazonQOAuthPrerequisites;

  /// No description provided for @llmAuthenticationMethodLabel.
  ///
  /// In en, this message translates to:
  /// **'Authentication method'**
  String get llmAuthenticationMethodLabel;

  /// No description provided for @llmAuthorizationSource.
  ///
  /// In en, this message translates to:
  /// **'Authorization source: {source}'**
  String llmAuthorizationSource(Object source);

  /// No description provided for @llmCheckZedKeychain.
  ///
  /// In en, this message translates to:
  /// **'Check Zed keychain?'**
  String get llmCheckZedKeychain;

  /// LLM account management UI text.
  ///
  /// In en, this message translates to:
  /// **'Delete “{account}”, revoke its OAuth authorization, and remove the account from model groups?'**
  String llmConfirmDeleteAccountWithOAuth(String account);

  /// No description provided for @llmDevinReauthSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Reauthenticate this account’s separate CLI sign-in.'**
  String get llmDevinReauthSubtitle;

  /// No description provided for @llmDevinReauthTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to the official Devin CLI again'**
  String get llmDevinReauthTitle;

  /// No description provided for @llmGitlabOAuthPrerequisites.
  ///
  /// In en, this message translates to:
  /// **'GitLab Duo OAuth requires a registered GitLab application with callback http://localhost:20128/callback and ai_features read_user permission. Enter its client ID and, when required by the app type, its client secret. Tokens are stored securely and refreshed when supported. A PAT can be selected separately.'**
  String get llmGitlabOAuthPrerequisites;

  /// No description provided for @llmGoogleOAuthPrerequisites.
  ///
  /// In en, this message translates to:
  /// **'This uses Google Generative Language API OAuth. It requires a Google Cloud project you manage, the Generative Language API enabled, and a configured Desktop OAuth client. Requests are billed to that project; this does not use Code Assist or AI Studio web sign-in.'**
  String get llmGoogleOAuthPrerequisites;

  /// No description provided for @llmImportCredentialsConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Import {provider} credentials?'**
  String llmImportCredentialsConfirmTitle(Object provider);

  /// LLM account import and route diagnostic text.
  ///
  /// In en, this message translates to:
  /// **'Imported {count} account(s). Remaining credentials were not imported because the keychain item changed, access was denied, or secure storage is unavailable.'**
  String llmImportStoppedAfterCredentialFailure(int count);

  /// No description provided for @llmImportZedCredentials.
  ///
  /// In en, this message translates to:
  /// **'Import API credentials from Zed'**
  String get llmImportZedCredentials;

  /// No description provided for @llmKeepOAuthClientSecretHelp.
  ///
  /// In en, this message translates to:
  /// **'Stored only in secure platform storage; leave empty to keep the current OAuth client secret.'**
  String get llmKeepOAuthClientSecretHelp;

  /// No description provided for @llmOAuthBrowserChoiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose sign-in browser'**
  String get llmOAuthBrowserChoiceTitle;

  /// No description provided for @llmOAuthBrowserInApp.
  ///
  /// In en, this message translates to:
  /// **'Built-in browser'**
  String get llmOAuthBrowserInApp;

  /// No description provided for @llmOAuthBrowserSystem.
  ///
  /// In en, this message translates to:
  /// **'System browser'**
  String get llmOAuthBrowserSystem;

  /// No description provided for @llmGoogleOAuthBilling.
  ///
  /// In en, this message translates to:
  /// **'Requests are billed to your Google Cloud project. Personal subscriptions do not apply.'**
  String get llmGoogleOAuthBilling;

  /// No description provided for @llmGoogleOAuthSetup.
  ///
  /// In en, this message translates to:
  /// **'Google OAuth setup'**
  String get llmGoogleOAuthSetup;

  /// No description provided for @llmOAuthGuideTitle.
  ///
  /// In en, this message translates to:
  /// **'Connect {provider}'**
  String llmOAuthGuideTitle(Object provider);

  /// No description provided for @llmOAuthGuideStepOne.
  ///
  /// In en, this message translates to:
  /// **'Open the authorization page.'**
  String get llmOAuthGuideStepOne;

  /// No description provided for @llmOAuthGuideStepTwo.
  ///
  /// In en, this message translates to:
  /// **'Sign in and approve access on this same device. Keep Stroom open.'**
  String get llmOAuthGuideStepTwo;

  /// No description provided for @llmOAuthGuideStepThree.
  ///
  /// In en, this message translates to:
  /// **'Stroom waits for and validates the callback, then saves the account automatically.'**
  String get llmOAuthGuideStepThree;

  /// No description provided for @llmOAuthGuideWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for authorization…'**
  String get llmOAuthGuideWaiting;

  /// No description provided for @llmOAuthSystemOnly.
  ///
  /// In en, this message translates to:
  /// **'In-app sign-in is unavailable. Use the system browser.'**
  String get llmOAuthSystemOnly;

  /// No description provided for @llmOAuthCopyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy sign-in link'**
  String get llmOAuthCopyLink;

  /// No description provided for @llmOAuthGuideTroubleshootTitle.
  ///
  /// In en, this message translates to:
  /// **'If authorization does not return'**
  String get llmOAuthGuideTroubleshootTitle;

  /// No description provided for @llmOAuthGuideTroubleshoot.
  ///
  /// In en, this message translates to:
  /// **'Use the same device and leave Stroom open while you sign in. You can reopen the authorization page. If it fails, cancel and start authorization again from the account editor; the existing account is kept.'**
  String get llmOAuthGuideTroubleshoot;

  /// No description provided for @llmOAuthGuideOpenAction.
  ///
  /// In en, this message translates to:
  /// **'Open authorization'**
  String get llmOAuthGuideOpenAction;

  /// No description provided for @llmOAuthGuideOpenAgain.
  ///
  /// In en, this message translates to:
  /// **'Open again'**
  String get llmOAuthGuideOpenAgain;

  /// No description provided for @llmOAuthGuideOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the system browser. Try again or cancel.'**
  String get llmOAuthGuideOpenFailed;

  /// No description provided for @llmOAuthGuideInAppSteps.
  ///
  /// In en, this message translates to:
  /// **'Open the authorization page in Stroom.\nSign in and approve access on this device. Keep Stroom open.\nStroom checks the callback and saves the account automatically.'**
  String get llmOAuthGuideInAppSteps;

  /// No description provided for @llmOAuthGuideOpenInApp.
  ///
  /// In en, this message translates to:
  /// **'Open in Stroom'**
  String get llmOAuthGuideOpenInApp;

  /// No description provided for @llmOAuthGuideChatGpt.
  ///
  /// In en, this message translates to:
  /// **'This connects with your ChatGPT plan. Model access and usage limits follow that plan.'**
  String get llmOAuthGuideChatGpt;

  /// No description provided for @llmOAuthGuideGoogle.
  ///
  /// In en, this message translates to:
  /// **'Use a Google Cloud project you manage, enable the Generative Language API, and provide a Desktop OAuth client. Requests are billed to that project.'**
  String get llmOAuthGuideGoogle;

  /// No description provided for @llmOAuthGuideGitLab.
  ///
  /// In en, this message translates to:
  /// **'Register a GitLab OAuth application with callback http://localhost:20128/callback and scopes ai_features read_user. Enter its client ID and, when required, client secret.'**
  String get llmOAuthGuideGitLab;

  /// No description provided for @llmOAuthGuideQoder.
  ///
  /// In en, this message translates to:
  /// **'Ask your Qoder service administrator for the authorization, token, user-info URLs, client ID, and client secret required by setup.'**
  String get llmOAuthGuideQoder;

  /// No description provided for @llmOAuthInstructions.
  ///
  /// In en, this message translates to:
  /// **'Open {provider} authorization and enter the code below. Stroom saves the account after authorization.'**
  String llmOAuthInstructions(Object provider);

  /// LLM account management UI text.
  ///
  /// In en, this message translates to:
  /// **'{limitation}\nSelect a supported authentication method before saving this account.'**
  String llmOAuthLimitationSaveMessage(String limitation);

  /// No description provided for @llmOpenProviderAuthorization.
  ///
  /// In en, this message translates to:
  /// **'Open {provider}'**
  String llmOpenProviderAuthorization(Object provider);

  /// LLM account management UI text.
  ///
  /// In en, this message translates to:
  /// **'{provider} authorization failed. Please start sign-in again.'**
  String llmProviderAuthorizationFailed(String provider);

  /// LLM account management UI text.
  ///
  /// In en, this message translates to:
  /// **'Credentials provided by {provider}'**
  String llmProviderCredential(String provider);

  /// LLM account management UI text.
  ///
  /// In en, this message translates to:
  /// **'Enterprise credentials provided by {provider}'**
  String llmProviderEnterpriseCredentials(String provider);

  /// No description provided for @llmProviderPresetLabel.
  ///
  /// In en, this message translates to:
  /// **'Provider preset'**
  String get llmProviderPresetLabel;

  /// LLM account management UI text.
  ///
  /// In en, this message translates to:
  /// **'Session token provided by {provider}'**
  String llmProviderSessionToken(String provider);

  /// No description provided for @llmPublicOauthClientSecretHelp.
  ///
  /// In en, this message translates to:
  /// **'Stored only in secure platform storage; public clients may leave this empty.'**
  String get llmPublicOauthClientSecretHelp;

  /// No description provided for @llmReauthorize.
  ///
  /// In en, this message translates to:
  /// **'Reauthorize'**
  String get llmReauthorize;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Upstream rejected the authentication'**
  String get llmRouteDecisionRequestAuthentication;

  /// No description provided for @llmSignInProvider.
  ///
  /// In en, this message translates to:
  /// **'Sign in to {provider}'**
  String llmSignInProvider(Object provider);

  /// No description provided for @llmSupportedAuthRequired.
  ///
  /// In en, this message translates to:
  /// **'Choose a supported authentication method before saving this account.'**
  String get llmSupportedAuthRequired;

  /// No description provided for @traeAuthorizationLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load the sign-in page. Cancel and try again.'**
  String get traeAuthorizationLoadError;

  /// No description provided for @traeAuthorizationTitle.
  ///
  /// In en, this message translates to:
  /// **'Connect Trae SOLO'**
  String get traeAuthorizationTitle;

  /// No description provided for @llmAccountUiEditCredentials.
  ///
  /// In en, this message translates to:
  /// **'Update API credentials'**
  String get llmAccountUiEditCredentials;

  /// No description provided for @providerSetupTitle.
  ///
  /// In en, this message translates to:
  /// **'Add an AI provider'**
  String get providerSetupTitle;

  /// No description provided for @providerSetupDescription.
  ///
  /// In en, this message translates to:
  /// **'Choose a supported API, then enter its endpoint and, if needed, its API key.'**
  String get providerSetupDescription;

  /// No description provided for @providerSetupChooseProvider.
  ///
  /// In en, this message translates to:
  /// **'Choose a provider'**
  String get providerSetupChooseProvider;

  /// No description provided for @providerSetupSearchProviders.
  ///
  /// In en, this message translates to:
  /// **'Search providers'**
  String get providerSetupSearchProviders;

  /// No description provided for @providerSetupFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get providerSetupFilterAll;

  /// No description provided for @providerSetupCustomEndpoint.
  ///
  /// In en, this message translates to:
  /// **'Custom endpoint'**
  String get providerSetupCustomEndpoint;

  /// No description provided for @providerSetupNoProviders.
  ///
  /// In en, this message translates to:
  /// **'No providers match your search.'**
  String get providerSetupNoProviders;

  /// No description provided for @providerSetupFilterOpenAi.
  ///
  /// In en, this message translates to:
  /// **'OpenAI Chat'**
  String get providerSetupFilterOpenAi;

  /// No description provided for @providerSetupFilterAnthropic.
  ///
  /// In en, this message translates to:
  /// **'Anthropic Messages'**
  String get providerSetupFilterAnthropic;

  /// No description provided for @providerSetupFilterResponses.
  ///
  /// In en, this message translates to:
  /// **'Responses API'**
  String get providerSetupFilterResponses;

  /// Account authentication label.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get llmAccountUiAuthUnavailable;

  /// No description provided for @llmSearchProvidersAndPresets.
  ///
  /// In en, this message translates to:
  /// **'Search providers or sign-in methods'**
  String get llmSearchProvidersAndPresets;

  /// Device authorization guide title.
  ///
  /// In en, this message translates to:
  /// **'Connect {provider}'**
  String llmDeviceAuthorizationTitle(String provider);

  /// Guidance when a provider returns a complete verification URI.
  ///
  /// In en, this message translates to:
  /// **'Open the {provider} link; it may fill in the code automatically.'**
  String llmDeviceAuthorizationCompleteLink(String provider);

  /// Guidance when a provider does not return a complete verification URI.
  ///
  /// In en, this message translates to:
  /// **'Open {provider} verification and enter this code.'**
  String llmDeviceAuthorizationPasteCode(String provider);

  /// Copy device verification code action.
  ///
  /// In en, this message translates to:
  /// **'Copy code'**
  String get llmDeviceAuthorizationCopyCode;

  /// Copy confirmation for a device verification code.
  ///
  /// In en, this message translates to:
  /// **'Verification code copied.'**
  String get llmDeviceAuthorizationCodeCopied;

  /// Manual recovery when copying a device verification code fails.
  ///
  /// In en, this message translates to:
  /// **'Could not copy the code. Select it above and copy it manually.'**
  String get llmDeviceAuthorizationCopyFailed;

  /// Remaining validity time for a device code.
  ///
  /// In en, this message translates to:
  /// **'Code expires in {time}'**
  String llmDeviceAuthorizationExpiresIn(String time);

  /// Honest device code guidance when the provider supplies no expiry.
  ///
  /// In en, this message translates to:
  /// **'The provider does not publish a code expiry. Keep this dialog open; cancel and start again if approval stops responding.'**
  String get llmDeviceAuthorizationExpiryUnavailable;

  /// Device authorization polling status.
  ///
  /// In en, this message translates to:
  /// **'Waiting for {provider}…'**
  String llmDeviceAuthorizationWaiting(String provider);

  /// Expired device code recovery guidance.
  ///
  /// In en, this message translates to:
  /// **'This code has expired. Start a new authorization to get another code.'**
  String get llmDeviceAuthorizationExpired;

  /// Retry device authorization after failure or expiry.
  ///
  /// In en, this message translates to:
  /// **'Get a new code'**
  String get llmDeviceAuthorizationRetry;

  /// Recovery guidance when opening a verification page fails.
  ///
  /// In en, this message translates to:
  /// **'Could not open the verification page. Try the other browser option or copy the code.'**
  String get llmDeviceAuthorizationOpenFailed;

  /// Open the named provider verification page in Stroom.
  ///
  /// In en, this message translates to:
  /// **'Open {provider} in Stroom'**
  String llmDeviceAuthorizationOpenInApp(String provider);

  /// Open the named provider verification page in the system browser.
  ///
  /// In en, this message translates to:
  /// **'Open {provider} in system browser'**
  String llmDeviceAuthorizationOpenSystem(String provider);

  /// Short label for opening provider verification inside Stroom.
  ///
  /// In en, this message translates to:
  /// **'In Stroom'**
  String get llmDeviceAuthorizationInAppShort;

  /// Short label for opening provider verification in the system browser.
  ///
  /// In en, this message translates to:
  /// **'System browser'**
  String get llmDeviceAuthorizationSystemBrowserShort;

  /// Second step in device authorization.
  ///
  /// In en, this message translates to:
  /// **'Sign in to {provider} and approve access; enter the code if asked.'**
  String llmDeviceAuthorizationApproveStep(String provider);

  /// Final step in device authorization.
  ///
  /// In en, this message translates to:
  /// **'Stroom checks for approval and saves the account automatically.'**
  String get llmDeviceAuthorizationFinishStep;

  /// Provider approval succeeded; Stroom is finishing account setup.
  ///
  /// In en, this message translates to:
  /// **'Approval received. Finishing {provider} setup…'**
  String llmDeviceAuthorizationFinishing(String provider);

  /// Linux fallback when opening a verification page fails and the in-app browser is unavailable.
  ///
  /// In en, this message translates to:
  /// **'Could not open {provider}. Set a default system browser, then retry or copy the code.'**
  String llmDeviceAuthorizationLinuxBrowserFailed(String provider);

  /// Where to obtain credentials for a provider.
  ///
  /// In en, this message translates to:
  /// **'Get the required {authentication} for {provider} from its official account console. Confirm the API is enabled and the credential has model access.'**
  String llmAccountGuideGetCredential(String provider, String authentication);

  /// OAuth setup guidance.
  ///
  /// In en, this message translates to:
  /// **'For a new account, save to start provider authorization and follow the sign-in prompt. Existing authorization is reused; repeat it only if it expires or its configuration changes.'**
  String get llmAccountGuideOAuth;

  /// Guidance for routes that do not use a credential.
  ///
  /// In en, this message translates to:
  /// **'This authentication mode needs no credential. Confirm that the provider allows access without one.'**
  String get llmAccountGuideNoCredential;

  /// Guidance for custom endpoints that do not require authentication.
  ///
  /// In en, this message translates to:
  /// **'Enter the service base URL below. Use this option only if the service accepts requests without an API key.'**
  String get llmAccountGuideCustomNoAuth;

  /// API key source for custom endpoints.
  ///
  /// In en, this message translates to:
  /// **'Get the API key from the operator of the service at the configured endpoint.'**
  String get llmAccountGuideCustomCredential;

  /// No description provided for @providerSurfacesBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get providerSurfacesBack;

  /// No description provided for @providerSurfacesAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get providerSurfacesAdd;

  /// No description provided for @providerSurfacesProviders.
  ///
  /// In en, this message translates to:
  /// **'Providers'**
  String get providerSurfacesProviders;

  /// No description provided for @providerSurfacesModels.
  ///
  /// In en, this message translates to:
  /// **'Models'**
  String get providerSurfacesModels;

  /// No description provided for @providerSurfacesClear.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get providerSurfacesClear;

  /// No description provided for @providerSurfacesSearchProviders.
  ///
  /// In en, this message translates to:
  /// **'Search providers'**
  String get providerSurfacesSearchProviders;

  /// No description provided for @providerSurfacesSearchModels.
  ///
  /// In en, this message translates to:
  /// **'Search models'**
  String get providerSurfacesSearchModels;

  /// No description provided for @providerSurfacesNoResults.
  ///
  /// In en, this message translates to:
  /// **'No results found'**
  String get providerSurfacesNoResults;

  /// No description provided for @providerSurfacesAccountCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No accounts} =1{1 account} other{{count} accounts}}'**
  String providerSurfacesAccountCount(int count);

  /// No description provided for @providerSurfacesModelCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No models} =1{1 model} other{{count} models}}'**
  String providerSurfacesModelCount(int count);

  /// No description provided for @providerSurfacesAccountActions.
  ///
  /// In en, this message translates to:
  /// **'Account actions'**
  String get providerSurfacesAccountActions;

  /// No description provided for @providerSurfacesManageGroups.
  ///
  /// In en, this message translates to:
  /// **'Manage model groups'**
  String get providerSurfacesManageGroups;

  /// No description provided for @providerSurfacesReuseAccount.
  ///
  /// In en, this message translates to:
  /// **'Reuse an existing account'**
  String get providerSurfacesReuseAccount;

  /// No description provided for @providerSurfacesAvailableAccounts.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 available account} other{{count} available accounts}}'**
  String providerSurfacesAvailableAccounts(int count);

  /// No description provided for @providerSurfacesChooseAccount.
  ///
  /// In en, this message translates to:
  /// **'Choose an account'**
  String get providerSurfacesChooseAccount;

  /// No description provided for @providerSurfacesClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get providerSurfacesClose;

  /// No description provided for @providerSurfacesSearchAccounts.
  ///
  /// In en, this message translates to:
  /// **'Search account names'**
  String get providerSurfacesSearchAccounts;

  /// No description provided for @providerSurfacesNoAccountsFound.
  ///
  /// In en, this message translates to:
  /// **'No matching accounts found'**
  String get providerSurfacesNoAccountsFound;

  /// No description provided for @providerSurfacesAccountName.
  ///
  /// In en, this message translates to:
  /// **'Account name'**
  String get providerSurfacesAccountName;

  /// No description provided for @providerSurfacesApiKey.
  ///
  /// In en, this message translates to:
  /// **'API key'**
  String get providerSurfacesApiKey;

  /// No description provided for @providerSurfacesServiceUrl.
  ///
  /// In en, this message translates to:
  /// **'Service URL'**
  String get providerSurfacesServiceUrl;

  /// No description provided for @providerSurfacesProtocol.
  ///
  /// In en, this message translates to:
  /// **'Protocol'**
  String get providerSurfacesProtocol;

  /// No description provided for @providerSurfacesHideKey.
  ///
  /// In en, this message translates to:
  /// **'Hide API key'**
  String get providerSurfacesHideKey;

  /// No description provided for @providerSurfacesShowKey.
  ///
  /// In en, this message translates to:
  /// **'Show API key'**
  String get providerSurfacesShowKey;

  /// No description provided for @providerSurfacesAccountNameHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. My account'**
  String get providerSurfacesAccountNameHint;

  /// No description provided for @providerSurfacesApiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Paste an API key'**
  String get providerSurfacesApiKeyHint;

  /// No description provided for @providerSurfacesServiceUrlHint.
  ///
  /// In en, this message translates to:
  /// **'https://api.example.com/v1'**
  String get providerSurfacesServiceUrlHint;

  /// No description provided for @providerSurfacesRevealUnavailable.
  ///
  /// In en, this message translates to:
  /// **'API key cannot be revealed'**
  String get providerSurfacesRevealUnavailable;

  /// No description provided for @mediaProviderAddAccount.
  ///
  /// In en, this message translates to:
  /// **'Add {brand} account'**
  String mediaProviderAddAccount(String brand);

  /// No description provided for @mediaProviderEditAccount.
  ///
  /// In en, this message translates to:
  /// **'Edit {brand} account'**
  String mediaProviderEditAccount(String brand);

  /// No description provided for @mediaProviderAccountService.
  ///
  /// In en, this message translates to:
  /// **'Account and {service} service'**
  String mediaProviderAccountService(String service);

  /// No description provided for @mediaProviderProtocolOcr.
  ///
  /// In en, this message translates to:
  /// **'OpenAI Chat Completions'**
  String get mediaProviderProtocolOcr;

  /// No description provided for @mediaProviderProtocolAsr.
  ///
  /// In en, this message translates to:
  /// **'OpenAI Audio Transcriptions'**
  String get mediaProviderProtocolAsr;

  /// No description provided for @mediaProviderProtocolTts.
  ///
  /// In en, this message translates to:
  /// **'OpenAI Audio Speech'**
  String get mediaProviderProtocolTts;

  /// No description provided for @mediaProviderAdvancedSettings.
  ///
  /// In en, this message translates to:
  /// **'Advanced settings'**
  String get mediaProviderAdvancedSettings;

  /// No description provided for @mediaProviderReplaceCredential.
  ///
  /// In en, this message translates to:
  /// **'Replace API key'**
  String get mediaProviderReplaceCredential;

  /// No description provided for @mediaProviderRequiredFields.
  ///
  /// In en, this message translates to:
  /// **'Enter an account name and a complete API endpoint.'**
  String get mediaProviderRequiredFields;

  /// No description provided for @mediaProviderSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the account configuration. Try again.'**
  String get mediaProviderSaveFailed;

  /// No description provided for @mediaProviderConfirmDestinationTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm service destination'**
  String get mediaProviderConfirmDestinationTitle;

  /// No description provided for @mediaProviderConfirmDestinationMessage.
  ///
  /// In en, this message translates to:
  /// **'Stroom will send requests and, if provided, the API key to this service origin:\n{origin}\nContinue only if you trust it.'**
  String mediaProviderConfirmDestinationMessage(String origin);

  /// No description provided for @mediaProviderRotateCredentialTitle.
  ///
  /// In en, this message translates to:
  /// **'Replace shared API key'**
  String get mediaProviderRotateCredentialTitle;

  /// No description provided for @mediaProviderRotateCredentialMessage.
  ///
  /// In en, this message translates to:
  /// **'This changes the API key used by {count} linked services: {services}.'**
  String mediaProviderRotateCredentialMessage(int count, String services);

  /// No description provided for @mediaProviderConfirmButton.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get mediaProviderConfirmButton;

  /// No description provided for @mediaProviderTestSucceeded.
  ///
  /// In en, this message translates to:
  /// **'Connection test succeeded'**
  String get mediaProviderTestSucceeded;

  /// No description provided for @mediaProviderTestFailed.
  ///
  /// In en, this message translates to:
  /// **'Connection test failed'**
  String get mediaProviderTestFailed;

  /// No description provided for @mediaProviderNoCredential.
  ///
  /// In en, this message translates to:
  /// **'No API key'**
  String get mediaProviderNoCredential;

  /// No description provided for @llmRouteSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get llmRouteSignIn;

  /// No description provided for @llmRouteImport.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get llmRouteImport;

  /// No description provided for @llmRouteGateway.
  ///
  /// In en, this message translates to:
  /// **'Gateway'**
  String get llmRouteGateway;

  /// No description provided for @llmRouteWorkAccount.
  ///
  /// In en, this message translates to:
  /// **'Work or school account with a Copilot license. Grants offline access to mail, chats, channels, people, sites, transcripts and external items. Each message creates a retained conversation.'**
  String get llmRouteWorkAccount;

  /// No description provided for @llmWebCookieHint.
  ///
  /// In en, this message translates to:
  /// **'Browsers prevent web apps from setting the Cookie header. Add this account in the mobile or desktop app.'**
  String get llmWebCookieHint;

  /// No description provided for @llmNotionRetention.
  ///
  /// In en, this message translates to:
  /// **'Each message saves a new conversation in your Notion workspace.'**
  String get llmNotionRetention;

  /// No description provided for @llmPersonalSubscription.
  ///
  /// In en, this message translates to:
  /// **'Personal subscription'**
  String get llmPersonalSubscription;

  /// No description provided for @llmPersonalUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Personal sign-in is unavailable in this version. An API key cannot renew this account.'**
  String get llmPersonalUnavailable;

  /// No description provided for @llmApiKeyBillingNotice.
  ///
  /// In en, this message translates to:
  /// **'This key uses API quota and may incur charges. It does not sign you in to your personal chat account.'**
  String get llmApiKeyBillingNotice;

  /// No description provided for @llmPoeClientId.
  ///
  /// In en, this message translates to:
  /// **'Poe Client ID'**
  String get llmPoeClientId;

  /// No description provided for @llmPoePoints.
  ///
  /// In en, this message translates to:
  /// **'Uses your Poe points. You can also enter a key manually.'**
  String get llmPoePoints;

  /// No description provided for @llmPoeClientHelp.
  ///
  /// In en, this message translates to:
  /// **'Choose Create client on Poe, then paste the Client ID below. No client secret is needed.'**
  String get llmPoeClientHelp;

  /// No description provided for @llmLoopbackUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Web cannot receive the localhost callback. Sign in using the Stroom app.'**
  String get llmLoopbackUnavailable;

  /// No description provided for @llmEmbeddedUnavailable.
  ///
  /// In en, this message translates to:
  /// **'In-app sign-in is unavailable on this device.'**
  String get llmEmbeddedUnavailable;

  /// No description provided for @llmSubscriptionGateway.
  ///
  /// In en, this message translates to:
  /// **'{name} subscription gateway'**
  String llmSubscriptionGateway(Object name);

  /// No description provided for @llmSubscriptionGatewayGuide.
  ///
  /// In en, this message translates to:
  /// **'Use a trusted server already connected to your account. Check billing there. Enter only the gateway key, never cookies or account tokens.'**
  String get llmSubscriptionGatewayGuide;

  /// No description provided for @llmGatewayKey.
  ///
  /// In en, this message translates to:
  /// **'Gateway key'**
  String get llmGatewayKey;

  /// No description provided for @llmGatewaySetup.
  ///
  /// In en, this message translates to:
  /// **'Use a reachable HTTPS /v1 URL. Localhost means this device. On Web, allow the Stroom origin via CORS and avoid redirects. Disable paid fallback on the server. A listed model does not guarantee subscription access or quota.'**
  String get llmGatewaySetup;

  /// No description provided for @llmClaudeCliGuide.
  ///
  /// In en, this message translates to:
  /// **'Install native Claude Code in ~/.local/bin. Sign in through your default browser, then save. Text only, shared with your local Claude account.'**
  String get llmClaudeCliGuide;

  /// No description provided for @llmAgyGuide.
  ///
  /// In en, this message translates to:
  /// **'Install agy in ~/.local/bin. Sign in through your default browser, then save. Text only, shared across Antigravity entries.'**
  String get llmAgyGuide;

  /// No description provided for @llmCodeAssistGuide.
  ///
  /// In en, this message translates to:
  /// **'Code Assist requires interactive Google sign-in in a desktop terminal. Text only.'**
  String get llmCodeAssistGuide;

  /// No description provided for @llmGeminiCookieScope.
  ///
  /// In en, this message translates to:
  /// **'These cookies may also grant access to other Google services. Stroom sends them only to gemini.google.com.'**
  String get llmGeminiCookieScope;

  /// No description provided for @llmTwinMindRecovery.
  ///
  /// In en, this message translates to:
  /// **'Use a refresh token for the same Firebase project and user. If the old credential cannot identify the user, add a new account.'**
  String get llmTwinMindRecovery;

  /// No description provided for @llmCliWaiting.
  ///
  /// In en, this message translates to:
  /// **'Complete sign-in in your browser…'**
  String get llmCliWaiting;

  /// No description provided for @llmCliDesktop.
  ///
  /// In en, this message translates to:
  /// **'Local CLI sign-in requires Windows, macOS or Linux.'**
  String get llmCliDesktop;

  /// No description provided for @llmCliHelp.
  ///
  /// In en, this message translates to:
  /// **'Show setup steps'**
  String get llmCliHelp;

  /// No description provided for @llmCliSteps.
  ///
  /// In en, this message translates to:
  /// **'1. Install Node 24 in ~/.local/bin and Gemini CLI 0.74.0 under ~/.stroom-gemini (see docs/google-cli.md).\n2. Open a fresh terminal (PowerShell on Windows) outside any project and paste the command.\n3. Choose Login with Google and follow the prompts. Close the terminal, check the CLI and save.'**
  String get llmCliSteps;

  /// No description provided for @llmCliCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy login command'**
  String get llmCliCopy;

  /// No description provided for @llmCliCopied.
  ///
  /// In en, this message translates to:
  /// **'Command copied'**
  String get llmCliCopied;

  /// No description provided for @llmCliFailed.
  ///
  /// In en, this message translates to:
  /// **'Check the official installation and login, then try again.'**
  String get llmCliFailed;

  /// No description provided for @llmCliCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel sign-in'**
  String get llmCliCancel;

  /// No description provided for @llmCliSuccess.
  ///
  /// In en, this message translates to:
  /// **'Signed in. Save the account to use it.'**
  String get llmCliSuccess;

  /// No description provided for @llmClaudeCliChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking Claude Code sign-in…'**
  String get llmClaudeCliChecking;

  /// No description provided for @llmClaudeCliCheck.
  ///
  /// In en, this message translates to:
  /// **'Check Claude Code sign-in'**
  String get llmClaudeCliCheck;

  /// No description provided for @llmClaudeCliReady.
  ///
  /// In en, this message translates to:
  /// **'Claude Code is signed in.'**
  String get llmClaudeCliReady;

  /// No description provided for @llmCodingPlan.
  ///
  /// In en, this message translates to:
  /// **'Coding Plan'**
  String get llmCodingPlan;

  /// No description provided for @llmApiRegion.
  ///
  /// In en, this message translates to:
  /// **'API region'**
  String get llmApiRegion;

  /// No description provided for @llmDomesticRegion.
  ///
  /// In en, this message translates to:
  /// **'China'**
  String get llmDomesticRegion;

  /// No description provided for @llmInternationalRegion.
  ///
  /// In en, this message translates to:
  /// **'International'**
  String get llmInternationalRegion;

  /// No description provided for @llmAccountAdd.
  ///
  /// In en, this message translates to:
  /// **'Add account'**
  String get llmAccountAdd;

  /// Account usage and capability labels.
  ///
  /// In en, this message translates to:
  /// **'Supported'**
  String get llmAccountCapabilitySupported;

  /// Account usage and capability labels.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get llmAccountCapabilityUnknown;

  /// Account usage and capability labels.
  ///
  /// In en, this message translates to:
  /// **'Unsupported'**
  String get llmAccountCapabilityUnsupported;

  /// No description provided for @llmAccountEditTitleEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit LLM account'**
  String get llmAccountEditTitleEdit;

  /// No description provided for @llmAccountEmpty.
  ///
  /// In en, this message translates to:
  /// **'No LLM accounts yet.'**
  String get llmAccountEmpty;

  /// No description provided for @llmAccountForThisRequest.
  ///
  /// In en, this message translates to:
  /// **'Account for this request'**
  String get llmAccountForThisRequest;

  /// No description provided for @llmAccountOverrideFallbackNotice.
  ///
  /// In en, this message translates to:
  /// **'The selected account is preferred for this turn. If it cannot be used, the model group may send the conversation and tool results to another member account.'**
  String get llmAccountOverrideFallbackNotice;

  /// LLM account management UI text.
  ///
  /// In en, this message translates to:
  /// **'Local model-group usage: {usage}'**
  String llmAccountGroupUsageSummary(String usage);

  /// No description provided for @llmAccountLabel.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get llmAccountLabel;

  /// Account usage and capability labels.
  ///
  /// In en, this message translates to:
  /// **'Unknown unit'**
  String get llmAccountMetricUnitUnknown;

  /// No description provided for @llmAccountName.
  ///
  /// In en, this message translates to:
  /// **'Account name'**
  String get llmAccountName;

  /// No description provided for @llmAccountRecentError.
  ///
  /// In en, this message translates to:
  /// **'Recent error: {error}'**
  String llmAccountRecentError(Object error);

  /// Account usage and capability labels.
  ///
  /// In en, this message translates to:
  /// **'Remaining quota:'**
  String get llmAccountRemainingQuotaLabel;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'ACP does not provide a stable model catalog; use the official CLI\'s current default model.'**
  String get llmAccountUiACPDoes;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'AI Horde uses fixed HTTPS Chat endpoint'**
  String get llmAccountUiAIHorde;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'AI Horde API Key (optional priority)'**
  String get llmAccountUiAIHordeAPI;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'AI Horde\'s anonymous key or priority API Key is only sent to its fixed chat service endpoint.'**
  String get llmAccountUiAIHordeS;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'API Keys can be added as multiple independent connections and polled through model groups. Anonymous mode only displays and calls confirmed free models; the account directory is not used.'**
  String get llmAccountUiAPIKeys;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'AWS Access + Secret Key (Session Token optional)'**
  String get llmAccountUiAWSAccess;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'AWS Bedrock user-supplied static credentials'**
  String get llmAccountUiAWSBedrock;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'AWS Builder ID OAuth Credentials JSON'**
  String get llmAccountUiAWSBuilder;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'AWS default credential chain'**
  String get llmAccountUiAWSDefault;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Ability unknown'**
  String get llmAccountUiAbilityUnknown;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Ability values can only be true or false.'**
  String get llmAccountUiAbilityValues;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Account and upstream model'**
  String get llmAccountUiAccountAnd;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Account deletion failed.'**
  String get llmAccountUiAccountDeletion;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Account saving failed. Please check your account information and secure storage status.'**
  String get llmAccountUiAccountSaving;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Accounts can participate in their model group routing.'**
  String get llmAccountUiAccountsCan;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Add model group'**
  String get llmAccountUiAddModel;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Amazon Q Developer Region'**
  String get llmAccountUiAmazonQ;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Anonymous (free models only)'**
  String get llmAccountUiAnonymousFree;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Anonymous mode only allows openrouter/free. After connecting the account, you can use the models in the account directory.'**
  String get llmAccountUiAnonymousMode;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Auggie CLI model list did not return catalog; fixed model catalog retained.'**
  String get llmAccountUiAuggieCLI;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Auggie CLI is installed and running.'**
  String get llmAccountUiAuggieCLIIs;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Available models depend on Openference account plan; offline model catalog does not imply authorization.'**
  String get llmAccountUiAvailableModels;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'calendar time zone'**
  String get llmAccountUiCalendarTime;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'calendar window'**
  String get llmAccountUiCalendarWindow;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'ChatAdapter does not currently support this connector.'**
  String get llmAccountUiChatAdapterDoes;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'ChatAdapter does not currently support this connector; after saving, the account\'s model group will not appear in the chat and Task Flow model selectors.'**
  String get llmAccountUiChatAdapterDoesNot;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Check local Codex CLI login status'**
  String get llmAccountUiCheckLocal;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Cline uses fixed service endpoints'**
  String get llmAccountUiClineUses;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Cloudflare Workers AI only provides a catalog of verified fixed models.'**
  String get llmAccountUiCloudflareWorkers;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'CodeBuddy Domestic Device OAuth'**
  String get llmAccountUiCodeBuddyDomestic;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'CodeBuddy International Device OAuth'**
  String get llmAccountUiCodeBuddyInternational;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Code review quota remaining'**
  String get llmAccountUiCodeReview;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Codex CLI is logged in and ready to run.'**
  String get llmAccountUiCodexCLI;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Command Code model capabilities can only be declared by upstream directories.'**
  String get llmAccountUiCommandCode;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Concurrency limit'**
  String get llmAccountUiConcurrencyLimit;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Connection status unknown'**
  String get llmAccountUiConnectionStatus;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'connection status'**
  String get llmAccountUiConnectionStatusText;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Copy the full path to the devin executable file from the official Devin installation location.'**
  String get llmAccountUiCopyThe;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Current model group'**
  String get llmAccountUiCurrentModel;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Custom OpenAI compatible endpoint'**
  String get llmAccountUiCustomOpenAI;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Daily quota remaining'**
  String get llmAccountUiDailyQuota;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'daily'**
  String get llmAccountUiDailyText;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'day window'**
  String get llmAccountUiDayWindow;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Default API protocol'**
  String get llmAccountUiDefaultAPI;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Delete model group'**
  String get llmAccountUiDeleteModel;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Each Cline API Key needs to be saved as an independent account. The model catalog is refreshed separately by Cline or ClinePass; the catalog itself does not mean that the account has subscription authorization.'**
  String get llmAccountUiEachCline;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Endpoint address (fill in if required by the connector)'**
  String get llmAccountUiEndpointAddress;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Enter Azure OpenAI resource or Azure AI Foundry host; deployment and version are configured separately.'**
  String get llmAccountUiEnterAzure;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Failed to read the model directory, please check the account authentication and connection settings.'**
  String get llmAccountUiFailedTo;

  /// No description provided for @llmAccountSaved.
  ///
  /// In en, this message translates to:
  /// **'Account saved'**
  String get llmAccountSaved;

  /// No description provided for @llmAccountOptions.
  ///
  /// In en, this message translates to:
  /// **'Name, models and connection settings'**
  String get llmAccountOptions;

  /// No description provided for @llmAccountCatalogRefreshed.
  ///
  /// In en, this message translates to:
  /// **'Model catalog refreshed'**
  String get llmAccountCatalogRefreshed;

  /// No description provided for @llmAccountSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'Account saved, but synchronization failed. Check your settings.'**
  String get llmAccountSyncFailed;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Find the Account ID on the right side of the Cloudflare Dashboard.'**
  String get llmAccountUiFindThe;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Fixed HTTPS API endpoint using Command Code.'**
  String get llmAccountUiFixedHTTPS;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Fixed HTTPS Chat Completions endpoint using Cline.'**
  String get llmAccountUiFixedHTTPSChat;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Fixed HTTPS endpoint using Kilo Code model gateway.'**
  String get llmAccountUiFixedHTTPSEndpoint;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Fixed service endpoint'**
  String get llmAccountUiFixedService;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'fixed value'**
  String get llmAccountUiFixedValue;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'For example Asia/Taipei or UTC'**
  String get llmAccountUiForExample;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Get the User API Key (crsr_… or grok_…) from cursor.com/dashboard/api. Cursor IDE login will not be read.'**
  String get llmAccountUiGetThe;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'GitHub Enterprise Cloud or Server must have Copilot enabled and allow device OAuth. Use the HTTPS instance address; the OAuth application client ID can be provided by the administrator, or left blank to use the public client ID.'**
  String get llmAccountUiGitHubEnterprise;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'GitLab User Settings → Applications'**
  String get llmAccountUiGitLabUser;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Google Cloud project ID'**
  String get llmAccountUiGoogleCloud;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Google service account'**
  String get llmAccountUiGoogleService;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Grok Build only opens catalogs of verified subscription models.'**
  String get llmAccountUiGrokBuild;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Group members under the same model reference must use the same chat protocol.'**
  String get llmAccountUiGroupMembers;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'5 hour window'**
  String get llmAccountUiHourWindow;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'5 hours'**
  String get llmAccountUiHoursText;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'I have installed and trusted this executable from Devin official channels'**
  String get llmAccountUiIHave;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Import API credentials from Zed'**
  String get llmAccountUiImportAPI;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Import this account'**
  String get llmAccountUiImportThis;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Inherit account default agreement'**
  String get llmAccountUiInheritAccount;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Insufficient upstream quota'**
  String get llmAccountUiInsufficientUpstream;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Keep checking'**
  String get llmAccountUiKeepChecking;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Kilo Code Device OAuth'**
  String get llmAccountUiKiloCodeDevice;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Kilo Code uses fixed service endpoints'**
  String get llmAccountUiKiloCodeUses;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Kimi Code accounts can only use verified Coding Plan models.'**
  String get llmAccountUiKimiCodeAccounts;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Kimi Code CLI only opens the verified Coding Plan model directory.'**
  String get llmAccountUiKimiCodeCLI;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'LLM account and model group'**
  String get llmAccountUiLLMAccount;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'least used'**
  String get llmAccountUiLeastUsed;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Leave blank to use the official model catalog and API endpoints for this account type.'**
  String get llmAccountUiLeaveBlank;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Leave blank to retain current security credentials'**
  String get llmAccountUiLeaveBlankTo;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Leave blank to indicate no restriction; account and model group are configured separately.'**
  String get llmAccountUiLeaveBlankToIndicate;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Legacy AI Studio relay (discontinued)'**
  String get llmAccountUiLegacyAI;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Legacy AI Studio web session connections have been retired, please use API Key or supported OAuth instead.'**
  String get llmAccountUiLegacyAIStudio;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Local model reference ID'**
  String get llmAccountUiLocalModel;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Local observation usage is unknown (routing record cannot be read)'**
  String get llmAccountUiLocalObservationUsage;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Local references are used for compatibility with existing session model IDs; account members will only participate in selection within this stable group.'**
  String get llmAccountUiLocalReferences;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Local statistics for the last 62 days do not represent account balance.'**
  String get llmAccountUiLocalStatistics;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Log back into the official Devin CLI'**
  String get llmAccountUiLogBack;

  /// Zed keychain import behavior when macOS denies an item request.
  ///
  /// In en, this message translates to:
  /// **'If macOS denies a keychain request, that entry is skipped.'**
  String get llmAccountUiMacOSDenied;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'macOS may ask, item by item, whether to allow Stroom to check for matching keychain entries when generating an importable manifest.'**
  String get llmAccountUiMacOSMay;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Main window balance remaining'**
  String get llmAccountUiMainWindow;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Model API protocol'**
  String get llmAccountUiModelAPI;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Model group deletion failed.'**
  String get llmAccountUiModelGroup;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Model group local cumulative usage: unknown'**
  String get llmAccountUiModelGroupLocal;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Model group local cumulative usage: unknown (routing record cannot be read)'**
  String get llmAccountUiModelGroupLocalCumulative;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Model group name'**
  String get llmAccountUiModelGroupName;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Model ID and context length come from a fixed catalog; other capabilities remain unknown.'**
  String get llmAccountUiModelID;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'model to configure'**
  String get llmAccountUiModelTo;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Models and capabilities come from the upstream directory; above for each model, select the API protocols it declares to support.'**
  String get llmAccountUiModelsAndCapabilities;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Models come from the Kilo Code directory; API Key and Device OAuth use their own saved credentials.'**
  String get llmAccountUiModelsCome;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Models come from Cline\'s Chat Completions catalog; availability is determined by corresponding account and subscription.'**
  String get llmAccountUiModelsComeFrom;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'month window'**
  String get llmAccountUiMonthWindow;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Monthly quota remaining'**
  String get llmAccountUiMonthlyQuota;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'monthly'**
  String get llmAccountUiMonthlyText;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Native compatible endpoint, no credentials'**
  String get llmAccountUiNativeCompatible;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'No API key is required; the optional key is used for identification only.'**
  String get llmAccountUiNoAPI;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'No authentication'**
  String get llmAccountUiNoCertification;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'No local records (last 62 days)'**
  String get llmAccountUiNoLocal;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'No readable Zed OpenAI, Anthropic, Google, Mistral or xAI credentials found.'**
  String get llmAccountUiNoReadable;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Official Devin CLI independent login'**
  String get llmAccountUiOfficialDevin;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Official Devin CLI executable absolute path'**
  String get llmAccountUiOfficialDevinCLI;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Old session reference required member'**
  String get llmAccountUiOldSession;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'One per line: model ID, streaming, vision, tools'**
  String get llmAccountUiOnePer;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Only launch the official devin CLI. The login configuration is saved in the Stroom application directory independent of this account; the host Devin login or API key will not be read.'**
  String get llmAccountUiOnlyLaunch;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Only saved in platform secure storage; can be left blank for public clients.'**
  String get llmAccountUiOnlySaved;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Only stored in platform secure storage.'**
  String get llmAccountUiOnlyStored;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Paste Cloud-IDE-JWT'**
  String get llmAccountUiPasteCloud;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Paste the JWT itself or the complete “Cloud-IDE-JWT <token>” request header value. Import tokens are not automatically refreshed; credentials for in-app Trae logins are automatically refreshed when they expire.'**
  String get llmAccountUiPasteThe;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Percentage'**
  String get llmAccountUiPercentageText;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Please add models to your account first, and then create a model group.'**
  String get llmAccountUiPleaseAdd;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Please confirm that this executable file comes from Devin official installation channel.'**
  String get llmAccountUiPleaseConfirm;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Please enter an account name.'**
  String get llmAccountUiPleaseEnter;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Please enter a valid HTTPS Qoder OAuth admin endpoint.'**
  String get llmAccountUiPleaseEnterA;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Please enter a valid Azure HTTPS resource host, deployment ID, and API version.'**
  String get llmAccountUiPleaseEnterAValid;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Please enter a valid Amazon Q OAuth credentials JSON and supported region.'**
  String get llmAccountUiPleaseEnterAValidAmazon;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Please enter a valid Cloudflare Account ID.'**
  String get llmAccountUiPleaseEnterAValidCloudflare;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Please enter a valid GitHub Enterprise HTTPS instance address.'**
  String get llmAccountUiPleaseEnterAValidGitHub;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Please enter QODER_OAUTH_CLIENT_ID and client secret.'**
  String get llmAccountUiPleaseEnterQODER;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Please enter the Cursor User API Key starting with crsr_.'**
  String get llmAccountUiPleaseEnterThe;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Please enter the Amazon Q credentials JSON containing the AWS Builder ID refresh token.'**
  String get llmAccountUiPleaseEnterTheAmazon;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Please enter your GitLab Duo OAuth client ID.'**
  String get llmAccountUiPleaseEnterYour;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Please fill in the full path to the official Devin CLI executable.'**
  String get llmAccountUiPleaseFill;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Please provide the Google OAuth Desktop client ID and corresponding client secret.'**
  String get llmAccountUiPleaseProvide;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Please refresh the model directory first and select the protocol in its supportedApiProtocols.'**
  String get llmAccountUiPleaseRefresh;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Please select a supported authentication method before saving this account.'**
  String get llmAccountUiPleaseSelect;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'polling'**
  String get llmAccountUiPollingText;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Prioritize consumption of lower balances'**
  String get llmAccountUiPrioritizeConsumption;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Prioritize higher balances'**
  String get llmAccountUiPrioritizeHigher;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Qoder administrator configures OAuth'**
  String get llmAccountUiQoderAdministrator;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Quota and Concurrency Strategy'**
  String get llmAccountUiQuotaAnd;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Quota and fallback strategy'**
  String get llmAccountUiQuotaAndFallback;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Quota and usage limit must be non-negative; percentage cannot exceed 100.'**
  String get llmAccountUiQuotaAndUsage;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Qwen Cloud region ID'**
  String get llmAccountUiQwenCloud;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get llmAccountUiReadyText;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Refresh model directory'**
  String get llmAccountUiRefreshModel;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Remove member'**
  String get llmAccountUiRemoveMember;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Request canceled'**
  String get llmAccountUiRequestCanceled;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Request'**
  String get llmAccountUiRequestText;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Retrust current CLI executable and update SHA-256'**
  String get llmAccountUiRetrustCurrent;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'rolling window'**
  String get llmAccountUiRollingWindow;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'SOLO uses a fixed Trae service endpoint; only send Cloud-IDE-JWT to that endpoint. Pasted tokens will need to be re-entered approximately 14 days later.'**
  String get llmAccountUiSOLOUses;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Same connector account'**
  String get llmAccountUiSameConnector;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Same priority selection'**
  String get llmAccountUiSamePriority;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Saved in platform secure storage'**
  String get llmAccountUiSavedIn;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Service account JSON'**
  String get llmAccountUiServiceAccount;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'session token'**
  String get llmAccountUiSessionToken;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Stroom Devin CLI login configuration created separately for this account'**
  String get llmAccountUiStroomDevin;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Stroom fixes the SHA-256 of the current file; refuses to start if the file is changed.'**
  String get llmAccountUiStroomFixes;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Submit to platform secure storage only; leave blank to preserve existing OAuth client secret.'**
  String get llmAccountUiSubmitTo;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Subscribe to OAuth'**
  String get llmAccountUiSubscribeTo;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Suspended'**
  String get llmAccountUiSuspendedText;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Test the local Auggie CLI'**
  String get llmAccountUiTestThe;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'The ability is explicitly declared; use vision=false to explicitly disable it, and leave it unknown if not filled in.'**
  String get llmAccountUiTheAbility;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'The account has been deleted, but the cleanup of the old configuration failed.'**
  String get llmAccountUiTheAccount;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'The account has been suspended and will not participate in routing.'**
  String get llmAccountUiTheAccountHas;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'The account needs to be re-authenticated before it can participate in routing.'**
  String get llmAccountUiTheAccountNeeds;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'The account or model group cannot be read.'**
  String get llmAccountUiTheAccountOr;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'The account was deleted, but the OAuth revocation failed. Please go to the provider account settings to revoke the authorization.'**
  String get llmAccountUiTheAccountWas;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'The calendar window needs to be filled in with the time zone.'**
  String get llmAccountUiTheCalendar;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'The concurrency upper limit must be a positive integer, or left blank to indicate no limit.'**
  String get llmAccountUiTheConcurrency;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'The connection status is unknown; the route can still try to request, please update the status according to the request result.'**
  String get llmAccountUiTheConnection;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'The corresponding members and local reference IDs of the old session model references need to be retained.'**
  String get llmAccountUiTheCorresponding;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'The deployment ID will be used as the account\'s unique upstream model ID.'**
  String get llmAccountUiTheDeployment;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'The legacy AI Studio web session connection has been retired. Please select an API Key or a supported OAuth and reauthorize.'**
  String get llmAccountUiTheLegacyAI;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'The model group failed to save. Please confirm that the corresponding upstream model exists in the member account.'**
  String get llmAccountUiTheModel;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'The model directory can be refreshed after saving the account and modifications.'**
  String get llmAccountUiTheModelDirectory;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'The model group currently has no members.'**
  String get llmAccountUiTheModelGroup;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'The optional AI Horde API Key only increases the queuing priority (kudos) and does not increase model permissions. Select \"No authentication\" to use anonymous mode.'**
  String get llmAccountUiTheOptional;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'The remaining amount of the sub-window'**
  String get llmAccountUiTheRemaining;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'The routing policy failed to be saved.'**
  String get llmAccountUiTheRouting;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'The selected CLI path is invalid or not executable.'**
  String get llmAccountUiTheSelected;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'There are no routable account members'**
  String get llmAccountUiThereAre;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'This account\'s model group will not appear in chat and Task Flow model selectors.'**
  String get llmAccountUiThisAccount;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'This step will not save the account; you still need to confirm the accounts you want to import one by one later.'**
  String get llmAccountUiThisStep;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Trae The login is not completed, please try again or use Cloud-IDE-JWT to import manually.'**
  String get llmAccountUiTraeThe;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Unable to read system keychain. Please check your system keychain access permissions and try again.'**
  String get llmAccountUiUnableTo;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'UncloseAI uses fixed OpenAI Chat Completions endpoint'**
  String get llmAccountUiUncloseAIUses;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'unit'**
  String get llmAccountUiUnitText;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Upstream connection failed'**
  String get llmAccountUiUpstreamConnection;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Upstream models and capabilities'**
  String get llmAccountUiUpstreamModels;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Upstream rejects request'**
  String get llmAccountUiUpstreamRejects;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Upstream request failed'**
  String get llmAccountUiUpstreamRequest;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Upstream requests are limited'**
  String get llmAccountUiUpstreamRequests;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Upstream service error'**
  String get llmAccountUiUpstreamService;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Use the native Codex CLI. Please run codex login in the terminal first; Stroom does not read or save CLI login data.'**
  String get llmAccountUiUseThe;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Use the native ZCode app-server and GLM Coding Plan. Please log in in the official ZCode app first if needed; Stroom does not read or save ZCode login data.'**
  String get llmAccountUiUseTheNative;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Using the AWS default credential chain for the run environment'**
  String get llmAccountUiUsingThe;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Vertex AI Partners requires a valid Google Cloud project and a service account with permissions; Express API Key only supports Gemini.'**
  String get llmAccountUiVertexAI;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Vertex AI Partners requires a valid project ID; the service account can be read from JSON, and the API Key must be bound to the project.'**
  String get llmAccountUiVertexAIPartners;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Weekly quota remaining'**
  String get llmAccountUiWeeklyQuota;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'weekly'**
  String get llmAccountUiWeeklyText;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'weekly window'**
  String get llmAccountUiWeeklyWindow;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'WorkBuddy CLI Device OAuth'**
  String get llmAccountUiWorkBuddyCLI;

  /// Account usage and capability labels.
  ///
  /// In en, this message translates to:
  /// **'Remaining'**
  String get llmAccountUsageRemainingLabel;

  /// Account usage and capability labels.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get llmAccountUsageTotalLabel;

  /// Account usage and capability labels.
  ///
  /// In en, this message translates to:
  /// **'Used'**
  String get llmAccountUsageUsedLabel;

  /// No description provided for @llmAccountUseModelGroup.
  ///
  /// In en, this message translates to:
  /// **'Use model group routing'**
  String get llmAccountUseModelGroup;

  /// No description provided for @llmAccountsTab.
  ///
  /// In en, this message translates to:
  /// **'Accounts'**
  String get llmAccountsTab;

  /// No description provided for @llmAddMember.
  ///
  /// In en, this message translates to:
  /// **'Add member'**
  String get llmAddMember;

  /// No description provided for @llmAddModelGroupMemberTitle.
  ///
  /// In en, this message translates to:
  /// **'Add model-group member'**
  String get llmAddModelGroupMemberTitle;

  /// Azure account API version field label.
  ///
  /// In en, this message translates to:
  /// **'Azure API version'**
  String get llmAzureApiVersionLabel;

  /// Azure account deployment field label.
  ///
  /// In en, this message translates to:
  /// **'Azure deployment ID'**
  String get llmAzureDeploymentIdLabel;

  /// No description provided for @llmAzureApiVersionHelp.
  ///
  /// In en, this message translates to:
  /// **'The default follows the Azure model catalog configuration.'**
  String get llmAzureApiVersionHelp;

  /// No description provided for @llmCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get llmCancel;

  /// No description provided for @llmCliReady.
  ///
  /// In en, this message translates to:
  /// **'{cli} CLI is installed and ready.'**
  String llmCliReady(Object cli);

  /// No description provided for @llmCloudflareAccountIdLabel.
  ///
  /// In en, this message translates to:
  /// **'Cloudflare account ID'**
  String get llmCloudflareAccountIdLabel;

  /// No description provided for @llmConcurrencyLimitLabel.
  ///
  /// In en, this message translates to:
  /// **'Concurrency limit'**
  String get llmConcurrencyLimitLabel;

  /// LLM account management UI text.
  ///
  /// In en, this message translates to:
  /// **'Delete “{account}” and remove the account from model groups?'**
  String llmConfirmDeleteAccount(String account);

  /// LLM account management UI text.
  ///
  /// In en, this message translates to:
  /// **'Delete routing for “{group}”? Existing conversation model references will not be changed.'**
  String llmConfirmDeleteModelGroup(String group);

  /// No description provided for @llmConnectionStatusLabel.
  ///
  /// In en, this message translates to:
  /// **'Connection status'**
  String get llmConnectionStatusLabel;

  /// No description provided for @llmDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get llmDelete;

  /// No description provided for @llmEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get llmEdit;

  /// No description provided for @llmFallbackScopeLabel.
  ///
  /// In en, this message translates to:
  /// **'Cross-account fallback scope'**
  String get llmFallbackScopeLabel;

  /// LLM account import and route diagnostic text.
  ///
  /// In en, this message translates to:
  /// **'Imported {count} account(s), but syncing the legacy configuration failed.'**
  String llmImportStoppedAfterLegacySyncFailure(int count);

  /// No description provided for @llmImportedAccounts.
  ///
  /// In en, this message translates to:
  /// **'Safely imported {count} provider accounts.'**
  String llmImportedAccounts(Object count);

  /// No description provided for @llmKeepLegacyGroup.
  ///
  /// In en, this message translates to:
  /// **'Keep model group for older conversations'**
  String get llmKeepLegacyGroup;

  /// LLM account management UI text.
  ///
  /// In en, this message translates to:
  /// **'Import “{account}” from the local keychain into a Stroom {provider} API account.'**
  String llmKeychainImportAccountSource(String account, String provider);

  /// LLM account management UI text.
  ///
  /// In en, this message translates to:
  /// **'This updates the Stroom account key and keeps its name, models, and routing settings.'**
  String get llmKeychainImportExistingAccountNotice;

  /// LLM account management UI text.
  ///
  /// In en, this message translates to:
  /// **'After you confirm, Stroom rereads and verifies the credential. The key is never shown in the interface.'**
  String get llmKeychainImportSecurityNote;

  /// LLM account import and route diagnostic text.
  ///
  /// In en, this message translates to:
  /// **'Last account attempted'**
  String get llmLastAttemptedAccount;

  /// No description provided for @llmLocalObservedUsageHeading.
  ///
  /// In en, this message translates to:
  /// **'Locally observed usage'**
  String get llmLocalObservedUsageHeading;

  /// No description provided for @llmMembersHeading.
  ///
  /// In en, this message translates to:
  /// **'Members'**
  String get llmMembersHeading;

  /// No description provided for @llmModelApiProtocolLabel.
  ///
  /// In en, this message translates to:
  /// **'Model API protocol'**
  String get llmModelApiProtocolLabel;

  /// No description provided for @llmModelGroupSettings.
  ///
  /// In en, this message translates to:
  /// **'Model group settings'**
  String get llmModelGroupSettings;

  /// No description provided for @llmModelGroupsTab.
  ///
  /// In en, this message translates to:
  /// **'Model groups'**
  String get llmModelGroupsTab;

  /// No description provided for @llmModelsCapabilitiesHeading.
  ///
  /// In en, this message translates to:
  /// **'Models and capabilities'**
  String get llmModelsCapabilitiesHeading;

  /// LLM account management UI text.
  ///
  /// In en, this message translates to:
  /// **'No account can handle {model}.'**
  String llmNoAccountCanProcessModel(String model);

  /// No description provided for @llmNoModelGroups.
  ///
  /// In en, this message translates to:
  /// **'No model groups yet.'**
  String get llmNoModelGroups;

  /// No description provided for @llmNoModelsConfigured.
  ///
  /// In en, this message translates to:
  /// **'No models configured'**
  String get llmNoModelsConfigured;

  /// No description provided for @llmOpenferenceCatalogNote.
  ///
  /// In en, this message translates to:
  /// **'Available models depend on the Openference account plan. An offline catalog does not grant access.'**
  String get llmOpenferenceCatalogNote;

  /// No description provided for @llmPriorityTierLabel.
  ///
  /// In en, this message translates to:
  /// **'Priority tier'**
  String get llmPriorityTierLabel;

  /// LLM account management UI text.
  ///
  /// In en, this message translates to:
  /// **'Tier {tier}'**
  String llmPriorityTierValue(int tier);

  /// No description provided for @llmQwenCloudRegionHelp.
  ///
  /// In en, this message translates to:
  /// **'The API key is tied to a region. Supported: ap-southeast-1, cn-beijing, eu-central-1, cn-hongkong, ap-northeast-1, us-east-1.'**
  String get llmQwenCloudRegionHelp;

  /// No description provided for @llmRemainingQuotaFloorLabel.
  ///
  /// In en, this message translates to:
  /// **'Minimum remaining quota'**
  String get llmRemainingQuotaFloorLabel;

  /// LLM account import and route diagnostic text.
  ///
  /// In en, this message translates to:
  /// **'This request used account'**
  String get llmRequestUsedAccount;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Invalid account ID'**
  String get llmRouteDecisionAccountIdInvalid;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Account deleted'**
  String get llmRouteDecisionAccountMissing;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Account has been suspended or needs to be re-authenticated'**
  String get llmRouteDecisionAccountUnavailable;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The balance has reached or fallen below the reserve line'**
  String get llmRouteDecisionBalanceAtOrBelowReserve;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Quota unknown or units of measurement not comparable'**
  String get llmRouteDecisionBalanceUnknownOrIncomparable;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The account model does not support the capabilities required for this request'**
  String get llmRouteDecisionCapabilityMismatch;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The account or model group has reached the concurrency limit'**
  String get llmRouteDecisionConcurrencyLimit;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Connection status unknown'**
  String get llmRouteDecisionConnectionUnknown;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The connector protocol does not apply to this chat model'**
  String get llmRouteDecisionConnectorProtocolIncompatible;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Invalid conversation ID; session affinity not used'**
  String get llmRouteDecisionConversationIdInvalid;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The account is still in the fault cooldown period'**
  String get llmRouteDecisionCooldown;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Route according to the account selected by the user'**
  String get llmRouteDecisionExplicitAccountSelection;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The fallback range does not allow switching to this connector'**
  String get llmRouteDecisionFallbackScope;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Invalid quota window time zone configuration'**
  String get llmRouteDecisionInvalidWindowTimezone;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'This model is associated with multiple model groups at the same time'**
  String get llmRouteDecisionModelGroupAmbiguous;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'No stable model group found for this model'**
  String get llmRouteDecisionModelGroupMissing;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The account is not mapped to the selected model'**
  String get llmRouteDecisionModelMappingMismatch;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The corresponding upstream model cannot be found in the account'**
  String get llmRouteDecisionModelNotMapped;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Request canceled'**
  String get llmRouteDecisionRequestCancelled;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Failed to connect to upstream'**
  String get llmRouteDecisionRequestConnection;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Upstream rejected the request parameters'**
  String get llmRouteDecisionRequestInvalidRequest;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Upstream request failed'**
  String get llmRouteDecisionRequestOther;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Upstream reports that the quota has been exhausted'**
  String get llmRouteDecisionRequestQuotaExhausted;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Upstream flow control'**
  String get llmRouteDecisionRequestRateLimited;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Upstream service error'**
  String get llmRouteDecisionRequestServer;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The remaining limit is unknown, so the reserve line cannot be determined'**
  String get llmRouteDecisionReserveBalanceUnknown;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The remaining quota is below the reserve line'**
  String get llmRouteDecisionReserveFloor;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The remaining credit limit is below the reserve line'**
  String get llmRouteDecisionReserveFloorReached;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The usage of requests in progress is unknown, so the reserve line cannot be determined.'**
  String get llmRouteDecisionReserveInFlightUsageUnknown;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The total quota amount is unknown, so the reserve line cannot be calculated'**
  String get llmRouteDecisionReserveTotalUnknown;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Total limit amount is unknown or not comparable'**
  String get llmRouteDecisionReserveTotalUnknownOrIncomparable;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The unit of measurement for the reserve line is unknown or not comparable'**
  String get llmRouteDecisionReserveUnitUnknownOrIncomparable;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The estimated request usage is unknown, so the reserve line cannot be determined.'**
  String get llmRouteDecisionReserveUsageEstimateUnknown;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The selected account does not belong to the current model group'**
  String get llmRouteDecisionSelectedAccountOutsideGroup;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Use the most recent successful account from this conversation'**
  String get llmRouteDecisionSessionAffinity;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Account continuity could not be saved this time'**
  String get llmRouteDecisionSessionAffinityPersistenceFailed;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Usage limit reached'**
  String get llmRouteDecisionUsageCeiling;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Usage limit reached'**
  String get llmRouteDecisionUsageCeilingReached;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The total amount used is unknown, so the upper limit cannot be determined'**
  String get llmRouteDecisionUsageCeilingTotalUnknown;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The estimated usage of the request is unknown, and the upper limit cannot be determined'**
  String get llmRouteDecisionUsageEstimateUnknown;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The usage of the request in progress is unknown, and the upper limit cannot be determined'**
  String get llmRouteDecisionUsageInFlightUnknown;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'The usage amount does not match the data source of the quota'**
  String get llmRouteDecisionUsageSourceMismatch;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Usage measurement units do not match'**
  String get llmRouteDecisionUsageUnitMismatch;

  /// Route diagnostic reason shown on account/model-group cards.
  ///
  /// In en, this message translates to:
  /// **'Usage unknown, unable to determine limit'**
  String get llmRouteDecisionUsageUnknown;

  /// No description provided for @llmRoutingPolicyTitle.
  ///
  /// In en, this message translates to:
  /// **'Routing policy for {target}'**
  String llmRoutingPolicyTitle(Object target);

  /// No description provided for @llmSamePrioritySelectionLabel.
  ///
  /// In en, this message translates to:
  /// **'Selection among same-priority accounts'**
  String get llmSamePrioritySelectionLabel;

  /// No description provided for @llmSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get llmSave;

  /// No description provided for @llmSaveBeforeModelRefresh.
  ///
  /// In en, this message translates to:
  /// **'After saving, refresh the model list from your account.'**
  String get llmSaveBeforeModelRefresh;

  /// No description provided for @llmSavePolicy.
  ///
  /// In en, this message translates to:
  /// **'Save policy'**
  String get llmSavePolicy;

  /// No description provided for @llmTestLocalCli.
  ///
  /// In en, this message translates to:
  /// **'Test local {cli} CLI'**
  String llmTestLocalCli(Object cli);

  /// No description provided for @llmTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get llmTypeLabel;

  /// No description provided for @llmUpstreamModelLabel.
  ///
  /// In en, this message translates to:
  /// **'Upstream model'**
  String get llmUpstreamModelLabel;

  /// No description provided for @llmUsageQuotaHeading.
  ///
  /// In en, this message translates to:
  /// **'Usage and quota'**
  String get llmUsageQuotaHeading;

  /// No description provided for @llmValueLabel.
  ///
  /// In en, this message translates to:
  /// **'Value'**
  String get llmValueLabel;

  /// No description provided for @llmWindowModeLabel.
  ///
  /// In en, this message translates to:
  /// **'Window mode'**
  String get llmWindowModeLabel;

  /// No description provided for @llmWindowUsageCeilingLabel.
  ///
  /// In en, this message translates to:
  /// **'Window usage ceiling'**
  String get llmWindowUsageCeilingLabel;

  /// No description provided for @llmAccountUiEditAccount.
  ///
  /// In en, this message translates to:
  /// **'Edit account settings'**
  String get llmAccountUiEditAccount;

  /// No description provided for @llmGroupMemberCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No members} one{1 member} other{{count} members}}'**
  String llmGroupMemberCount(int count);

  /// No description provided for @llmAccountUiModelName.
  ///
  /// In en, this message translates to:
  /// **'Model name'**
  String get llmAccountUiModelName;

  /// No description provided for @llmAccountUiRemainingQuota.
  ///
  /// In en, this message translates to:
  /// **'Remaining quota'**
  String get llmAccountUiRemainingQuota;

  /// No description provided for @llmAccountUiCatalogSource.
  ///
  /// In en, this message translates to:
  /// **'Catalog source'**
  String get llmAccountUiCatalogSource;

  /// No description provided for @llmAccountUiInheritProtocol.
  ///
  /// In en, this message translates to:
  /// **'Inherit account default'**
  String get llmAccountUiInheritProtocol;

  /// No description provided for @llmGroupNeedsAttention.
  ///
  /// In en, this message translates to:
  /// **'A member needs attention'**
  String get llmGroupNeedsAttention;

  /// No description provided for @llmAccountUiManageCatalog.
  ///
  /// In en, this message translates to:
  /// **'Manage catalog'**
  String get llmAccountUiManageCatalog;

  /// No description provided for @llmAccountUiEditModel.
  ///
  /// In en, this message translates to:
  /// **'Edit model'**
  String get llmAccountUiEditModel;

  /// No description provided for @llmAccountUiPause.
  ///
  /// In en, this message translates to:
  /// **'Pause account'**
  String get llmAccountUiPause;

  /// No description provided for @llmAccountUiResume.
  ///
  /// In en, this message translates to:
  /// **'Resume account'**
  String get llmAccountUiResume;

  /// No description provided for @llmAccountUiSearchModels.
  ///
  /// In en, this message translates to:
  /// **'Search models'**
  String get llmAccountUiSearchModels;

  /// No description provided for @llmAccountUiSearchModelsHint.
  ///
  /// In en, this message translates to:
  /// **'Name or upstream ID'**
  String get llmAccountUiSearchModelsHint;

  /// No description provided for @llmAccountUiCatalogGuidance.
  ///
  /// In en, this message translates to:
  /// **'Provider catalog entries can be refreshed; local model settings remain editable.'**
  String get llmAccountUiCatalogGuidance;

  /// No description provided for @llmAccountUiManualGuidance.
  ///
  /// In en, this message translates to:
  /// **'Manual model entries can be managed in the catalog editor.'**
  String get llmAccountUiManualGuidance;

  /// No description provided for @llmAccountUiNoMatchingModels.
  ///
  /// In en, this message translates to:
  /// **'No matching models.'**
  String get llmAccountUiNoMatchingModels;

  /// No description provided for @llmAccountUiDuplicateAlias.
  ///
  /// In en, this message translates to:
  /// **'This account already uses that local model reference in this group.'**
  String get llmAccountUiDuplicateAlias;

  /// No description provided for @llmAccountCapabilityChat.
  ///
  /// In en, this message translates to:
  /// **'Chat'**
  String get llmAccountCapabilityChat;

  /// No description provided for @llmAccountCapabilityVision.
  ///
  /// In en, this message translates to:
  /// **'Vision'**
  String get llmAccountCapabilityVision;

  /// No description provided for @llmAccountCapabilityTools.
  ///
  /// In en, this message translates to:
  /// **'Tools'**
  String get llmAccountCapabilityTools;

  /// No description provided for @llmAccountCapabilityReasoning.
  ///
  /// In en, this message translates to:
  /// **'Reasoning'**
  String get llmAccountCapabilityReasoning;

  /// No description provided for @llmAccountCapabilityAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get llmAccountCapabilityAudio;

  /// No description provided for @llmAccountCapabilityStreaming.
  ///
  /// In en, this message translates to:
  /// **'Streaming'**
  String get llmAccountCapabilityStreaming;

  /// No description provided for @llmAccountCapabilityTextOnly.
  ///
  /// In en, this message translates to:
  /// **'Text only'**
  String get llmAccountCapabilityTextOnly;

  /// No description provided for @llmAccountUiSupportedProtocols.
  ///
  /// In en, this message translates to:
  /// **'Supported protocols'**
  String get llmAccountUiSupportedProtocols;

  /// Account authentication label.
  ///
  /// In en, this message translates to:
  /// **'Setup token'**
  String get llmAccountUiSetupToken;

  /// Account authentication label.
  ///
  /// In en, this message translates to:
  /// **'Personal access token'**
  String get llmAccountUiPersonalAccessToken;

  /// No description provided for @siwcWelcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'You’re using your ChatGPT plan'**
  String get siwcWelcomeTitle;

  /// No description provided for @siwcWelcomeMessage.
  ///
  /// In en, this message translates to:
  /// **'Eligible AI requests in Stroom use the ChatGPT plan for this account. Manage plan usage and limits in ChatGPT settings.'**
  String get siwcWelcomeMessage;

  /// No description provided for @siwcWelcomeDismiss.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get siwcWelcomeDismiss;

  /// No description provided for @siwcManageUsage.
  ///
  /// In en, this message translates to:
  /// **'Manage usage'**
  String get siwcManageUsage;

  /// No description provided for @siwcManageUsageFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open ChatGPT usage settings. Please try again.'**
  String get siwcManageUsageFailed;

  /// No description provided for @llmChatGptSignInGuide.
  ///
  /// In en, this message translates to:
  /// **'Use your ChatGPT subscription allowance without an API key. Sign in and approve access in the browser. Keep Stroom open so it can save your account automatically.'**
  String get llmChatGptSignInGuide;

  /// No description provided for @llmChatGptSubscription.
  ///
  /// In en, this message translates to:
  /// **'ChatGPT subscription'**
  String get llmChatGptSubscription;

  /// No description provided for @llmLocalCodexCli.
  ///
  /// In en, this message translates to:
  /// **'Local Codex CLI'**
  String get llmLocalCodexCli;

  /// Local CLI onboarding and platform availability guidance.
  ///
  /// In en, this message translates to:
  /// **'Requires a local CLI on desktop; not available on web or mobile.'**
  String get llmAccountUiLocalCliUnavailable;

  /// Local CLI onboarding and platform availability guidance.
  ///
  /// In en, this message translates to:
  /// **'Use {alternative} instead'**
  String llmAccountUiLocalCliAlternative(String alternative);

  /// Local CLI onboarding and platform availability guidance.
  ///
  /// In en, this message translates to:
  /// **'Current action: {action}'**
  String llmAccountUiLocalCliCurrentAction(String action);

  /// Local CLI onboarding and platform availability guidance.
  ///
  /// In en, this message translates to:
  /// **'Expected: {result}'**
  String llmAccountUiLocalCliExpected(String result);

  /// Local CLI onboarding and platform availability guidance.
  ///
  /// In en, this message translates to:
  /// **'If it fails: {recovery}'**
  String llmAccountUiLocalCliRecovery(String recovery);

  /// Local CLI onboarding and platform availability guidance.
  ///
  /// In en, this message translates to:
  /// **'Prepare the local CLI'**
  String get llmAccountUiLocalCliStepPrepare;

  /// Local CLI onboarding and platform availability guidance.
  ///
  /// In en, this message translates to:
  /// **'Connect in Stroom'**
  String get llmAccountUiLocalCliStepConnect;

  /// Local CLI onboarding and platform availability guidance.
  ///
  /// In en, this message translates to:
  /// **'The account is saved and Stroom can start the local CLI.'**
  String get llmAccountUiLocalCliExpectedReady;

  /// Local CLI onboarding and platform availability guidance.
  ///
  /// In en, this message translates to:
  /// **'Confirm the official CLI is installed and signed in, then retry the check or save the account.'**
  String get llmAccountUiLocalCliRecoverySteps;

  /// Local CLI onboarding and platform availability guidance.
  ///
  /// In en, this message translates to:
  /// **'Install and sign in from the official app or terminal.'**
  String get llmAccountUiLocalCliStepActionPrepare;

  /// Local CLI onboarding and platform availability guidance.
  ///
  /// In en, this message translates to:
  /// **'Save the account; run its check button first when available.'**
  String get llmAccountUiLocalCliStepActionConnect;

  /// Local CLI onboarding guidance.
  ///
  /// In en, this message translates to:
  /// **'The local CLI is ready for Stroom to launch on this desktop.'**
  String get llmAccountUiLocalCliPrepared;

  /// Local CLI onboarding guidance.
  ///
  /// In en, this message translates to:
  /// **'Install Auggie CLI and sign in with `auggie login`; use Test below after saving the account.'**
  String get llmAccountUiLocalCliAuggiePreparation;

  /// Local CLI onboarding guidance.
  ///
  /// In en, this message translates to:
  /// **'Install the official Devin CLI, enter its full path below, and confirm that you trust the executable.'**
  String get llmAccountUiLocalCliDevinPreparation;

  /// Devin CLI reconnection guidance.
  ///
  /// In en, this message translates to:
  /// **'New account: save to start its isolated login. Existing account: select Reconnect official Devin CLI, then save.'**
  String get llmAccountUiLocalCliDevinConnectAction;

  /// Devin CLI reconnection guidance.
  ///
  /// In en, this message translates to:
  /// **'Check the executable path and trust setting below, then save again; for an existing account, enable reconnect first.'**
  String get llmAccountUiLocalCliDevinRecovery;

  /// Qoder PAT setup steps.
  ///
  /// In en, this message translates to:
  /// **'Create a Qoder Personal Access Token in the official Qoder account settings and copy the token beginning with pt-. Keep it private.'**
  String get llmAccountUiQoderPatPreparation;

  /// Qoder PAT setup steps.
  ///
  /// In en, this message translates to:
  /// **'You have a private Qoder token that starts with pt-.'**
  String get llmAccountUiQoderPatPrepared;

  /// Qoder PAT setup steps.
  ///
  /// In en, this message translates to:
  /// **'Enter the pt- token in the Qoder PAT field below, then save the account.'**
  String get llmAccountUiQoderPatConnectAction;

  /// Qoder PAT setup steps.
  ///
  /// In en, this message translates to:
  /// **'The saved token is ready for Qoder requests through the local qodercli.'**
  String get llmAccountUiQoderPatExpectedReady;

  /// Qoder PAT setup steps.
  ///
  /// In en, this message translates to:
  /// **'If the token is rejected, create a new pt- token in Qoder and replace the saved token.'**
  String get llmAccountUiQoderPatRecovery;

  /// Qoder PAT capability details.
  ///
  /// In en, this message translates to:
  /// **'Requests use the local qodercli, support text chat only, and can take up to 45 seconds.'**
  String get llmAccountUiQoderPatDetails;

  /// First step in the LLM account setup guide.
  ///
  /// In en, this message translates to:
  /// **'Prepare'**
  String get llmAccountGuidePrepare;

  /// Second step in the LLM account setup guide.
  ///
  /// In en, this message translates to:
  /// **'Enter and save'**
  String get llmAccountGuideConnect;

  /// Third step in the LLM account setup guide.
  ///
  /// In en, this message translates to:
  /// **'Verify models'**
  String get llmAccountGuideVerify;

  /// Guidance for anonymous provider access.
  ///
  /// In en, this message translates to:
  /// **'This mode needs no credential; only confirmed free models are available.'**
  String get llmAccountGuideAnonymous;

  /// Where to obtain cloud credential JSON.
  ///
  /// In en, this message translates to:
  /// **'Download the matching service-account or cloud credential JSON from your provider’s cloud console.'**
  String get llmAccountGuideJson;

  /// How to save account credentials safely.
  ///
  /// In en, this message translates to:
  /// **'Fill the required fields above and save. Secrets are kept in platform secure storage. Changing authentication method clears the unsaved credential draft.'**
  String get llmAccountGuideFillAndSave;

  /// How to verify model discovery and recover from errors.
  ///
  /// In en, this message translates to:
  /// **'Save first, then refresh the model catalog. If discovery fails, check the base URL, protocol, region, key permissions and model access; correct the fields and retry, or enter model IDs manually.'**
  String get llmAccountGuideModelRecovery;

  /// Azure model verification and recovery guidance.
  ///
  /// In en, this message translates to:
  /// **'Save first, then check that the Azure host and API version match your resource and that the key can use the deployment. This connector uses the deployment ID as its model. If verification fails, correct the host, deployment ID, API version, or permissions and retry.'**
  String get llmAccountGuideAzureModelRecovery;

  /// Button to open a verified official API key console.
  ///
  /// In en, this message translates to:
  /// **'Open official key console'**
  String get llmAccountGuideOpenConsole;

  /// Paste a credential from the clipboard.
  ///
  /// In en, this message translates to:
  /// **'Paste'**
  String get llmAccountGuidePaste;

  /// Choose a JSON credential file.
  ///
  /// In en, this message translates to:
  /// **'Choose JSON file'**
  String get llmAccountGuideChooseJson;

  /// Invalid JSON credential file feedback.
  ///
  /// In en, this message translates to:
  /// **'Credential content is not valid JSON for this authentication method.'**
  String get llmAccountGuideInvalidJson;

  /// Clipboard read failure shown below credential input.
  ///
  /// In en, this message translates to:
  /// **'Could not read the clipboard. Copy the credential again and try Paste.'**
  String get llmAccountGuideClipboardFailed;

  /// JSON credential file read failure feedback.
  ///
  /// In en, this message translates to:
  /// **'Could not read that JSON file. Choose another file or paste the JSON.'**
  String get llmAccountGuideJsonImportFailed;

  /// Unable to open the official provider console.
  ///
  /// In en, this message translates to:
  /// **'Could not open the provider console. Try opening its official address in a browser.'**
  String get llmAccountGuideOpenLinkFailed;

  /// No description provided for @llmAccountGoogleClientId.
  ///
  /// In en, this message translates to:
  /// **'Google OAuth Desktop client ID'**
  String get llmAccountGoogleClientId;

  /// No description provided for @llmAccountGoogleClientSecret.
  ///
  /// In en, this message translates to:
  /// **'Google OAuth client secret'**
  String get llmAccountGoogleClientSecret;

  /// No description provided for @llmAccountGitHubEnterpriseClientId.
  ///
  /// In en, this message translates to:
  /// **'GitHub Enterprise OAuth client ID (optional)'**
  String get llmAccountGitHubEnterpriseClientId;

  /// No description provided for @llmAccountGitLabClientId.
  ///
  /// In en, this message translates to:
  /// **'GitLab Duo OAuth client ID'**
  String get llmAccountGitLabClientId;

  /// No description provided for @llmAccountGitLabClientSecret.
  ///
  /// In en, this message translates to:
  /// **'GitLab Duo OAuth client secret'**
  String get llmAccountGitLabClientSecret;

  /// No description provided for @llmAccountGuideCookie.
  ///
  /// In en, this message translates to:
  /// **'Only use a trusted API that accepts Cookie directly. Paste the value manually (for example, sid=abc). Stroom won’t open a website or renew the Cookie.'**
  String get llmAccountGuideCookie;

  /// No description provided for @llmAccountGuideCookieUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter an HTTPS API base URL with its version and no login details, query or fragment.'**
  String get llmAccountGuideCookieUrl;

  /// No description provided for @llmAccountGuideCookieInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid Cookie value without the header name or attributes. Enter it again if the server or port changes.'**
  String get llmAccountGuideCookieInvalid;

  /// No description provided for @llmAccountGuideOmniRoute.
  ///
  /// In en, this message translates to:
  /// **'Use a trusted OmniRoute server with Web Cookie already connected. Check billing there. Enter only the gateway key, never cookies.'**
  String get llmAccountGuideOmniRoute;

  /// No description provided for @llmAccountGuideLmStudio.
  ///
  /// In en, this message translates to:
  /// **'Use the full LM Studio chat URL. On a phone, replace localhost with the address of your computer.'**
  String get llmAccountGuideLmStudio;

  /// Custom compatible endpoint base URL format.
  ///
  /// In en, this message translates to:
  /// **'Enter the API base URL, for example https://api.example.com/v1. Do not add a chat/completions path; Stroom adds the selected protocol path.'**
  String get llmAccountGuideBaseUrl;

  /// AWS credential chain setup guidance.
  ///
  /// In en, this message translates to:
  /// **'Configure the host AWS profile or instance role with Bedrock invoke permission; Stroom reads the default credential chain.'**
  String get llmAccountGuideAwsChain;

  /// Ollama localhost guidance for mobile and desktop.
  ///
  /// In en, this message translates to:
  /// **'For same-device Ollama use http://localhost:11434. On a phone, localhost means the phone; use the reachable host address and allow LAN access.'**
  String get llmAccountGuideOllamaLocal;

  /// Guidance for providers with managed or fixed model catalogs.
  ///
  /// In en, this message translates to:
  /// **'Save first and refresh the model catalog when enabled. If refresh is disabled, this connector supplies the models shown and they cannot be edited manually.'**
  String get llmAccountGuideCatalogManaged;

  /// Bedrock static AWS credential JSON fields and source.
  ///
  /// In en, this message translates to:
  /// **'Create JSON with AccessKeyId and SecretAccessKey from AWS IAM security credentials; include SessionToken for temporary keys.'**
  String get llmAccountGuideBedrockJson;

  /// Amazon Q Builder ID OAuth JSON setup.
  ///
  /// In en, this message translates to:
  /// **'Import AWS Builder ID OAuth JSON containing refresh_token. Do not paste browser cookies or an AWS account password.'**
  String get llmAccountGuideAmazonQJson;

  /// No description provided for @llmOcrAccountSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'OCR account sync failed. Check the settings in account management.'**
  String get llmOcrAccountSyncFailed;

  /// Account management UI copy.
  ///
  /// In en, this message translates to:
  /// **'Cross-account fallback scope'**
  String get llmAccountUiCrossAccount;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>[
        'ar',
        'de',
        'en',
        'es',
        'fr',
        'ja',
        'ko',
        'pt',
        'zh',
      ].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when language+country codes are specified.
  switch (locale.languageCode) {
    case 'ar':
      {
        switch (locale.countryCode) {
          case 'SA':
            return AppLocalizationsArSa();
        }
        break;
      }
    case 'de':
      {
        switch (locale.countryCode) {
          case 'DE':
            return AppLocalizationsDeDe();
        }
        break;
      }
    case 'en':
      {
        switch (locale.countryCode) {
          case 'US':
            return AppLocalizationsEnUs();
        }
        break;
      }
    case 'es':
      {
        switch (locale.countryCode) {
          case 'ES':
            return AppLocalizationsEsEs();
        }
        break;
      }
    case 'fr':
      {
        switch (locale.countryCode) {
          case 'FR':
            return AppLocalizationsFrFr();
        }
        break;
      }
    case 'ja':
      {
        switch (locale.countryCode) {
          case 'JP':
            return AppLocalizationsJaJp();
        }
        break;
      }
    case 'ko':
      {
        switch (locale.countryCode) {
          case 'KR':
            return AppLocalizationsKoKr();
        }
        break;
      }
    case 'pt':
      {
        switch (locale.countryCode) {
          case 'BR':
            return AppLocalizationsPtBr();
        }
        break;
      }
    case 'zh':
      {
        switch (locale.countryCode) {
          case 'CN':
            return AppLocalizationsZhCn();
        }
        break;
      }
  }

  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'de':
      return AppLocalizationsDe();
    case 'en':
      return AppLocalizationsEn();
    case 'es':
      return AppLocalizationsEs();
    case 'fr':
      return AppLocalizationsFr();
    case 'ja':
      return AppLocalizationsJa();
    case 'ko':
      return AppLocalizationsKo();
    case 'pt':
      return AppLocalizationsPt();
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
