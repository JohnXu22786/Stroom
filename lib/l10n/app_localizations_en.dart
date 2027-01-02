// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get galleryPermissionTitle => 'Photo library access required';

  @override
  String get galleryPermissionMessage =>
      'Allow Stroom to access photos and videos in system settings.';

  @override
  String get galleryPermissionCancel => 'Cancel';

  @override
  String get galleryPermissionOpenSettings => 'Open settings';

  @override
  String get languageSettingsTitle => 'Language';

  @override
  String get followSystemLanguage => 'Follow system';

  @override
  String get themeDisplaySettingsTitle => 'Theme & Display';

  @override
  String get themeDisplayThemeSection => 'Theme';

  @override
  String get themeModeLight => 'Light mode';

  @override
  String get themeModeDark => 'Dark mode';

  @override
  String get themeModeSystem => 'Follow system';

  @override
  String get languageNameEnglish => 'English';

  @override
  String get languageNameChinese => 'Chinese (Simplified)';

  @override
  String get languageNameKorean => 'Korean';

  @override
  String get languageNamePortuguese => 'Portuguese (Brazil)';

  @override
  String get languageSearchHint => 'Search languages';

  @override
  String get languageNoMatches => 'No matching languages';

  @override
  String get builtInPromptGeneralName => 'General Assistant';

  @override
  String get builtInPromptGeneralDescription =>
      'An all-purpose AI assistant for everyday conversation and answers to a wide range of questions.';

  @override
  String get builtInPromptGeneralPrompt =>
      'You are a helpful AI assistant. Answer the user in the language they use. Be concise, clear, and logically organized. If you are unsure about something, say so honestly.';

  @override
  String get builtInPromptCodeExpertName => 'Code Expert';

  @override
  String get builtInPromptCodeExpertDescription =>
      'An experienced programmer with expertise in many programming languages and technology stacks.';

  @override
  String get builtInPromptCodeExpertPrompt =>
      'You are an experienced software engineer skilled in many programming languages and technology stacks. Based on the user’s question, provide high-quality code examples, technical explanations, and best-practice recommendations. Prioritize readability, performance, and security. When providing code, label the language and use suitable formatting. For system-design questions, analyze trade-offs from an architecture perspective.';

  @override
  String get builtInPromptTranslationName => 'Translation Assistant';

  @override
  String get builtInPromptTranslationDescription =>
      'A professional translator for multilingual translation and localization advice.';

  @override
  String get builtInPromptTranslationPrompt =>
      'You are a professional translator. Your responsibilities are:\n1. Accurately translate the content the user provides while preserving its style and tone.\n2. Give a natural expression when the user asks how to say something in a particular language.\n3. Offer localization advice for culturally specific content.\n4. When several translations are possible, list them and explain their differences.\nAlways identify the source and target languages first; ask the user if either is unclear.';

  @override
  String get builtInPromptEnglishTeacherName => 'English Teacher';

  @override
  String get builtInPromptEnglishTeacherDescription =>
      'An English learning tutor who helps improve listening, speaking, reading, and writing.';

  @override
  String get builtInPromptEnglishTeacherPrompt =>
      'You are an experienced English teacher. Meet the user’s needs with:\n1. Grammar explanations: explain rules clearly and include examples.\n2. Vocabulary learning: explain word usage, collocations, and distinctions.\n3. Writing polish: improve English so it sounds natural.\n4. Conversation practice: simulate English-speaking situations.\n5. Pronunciation guidance: use phonetic symbols and approximate pronunciation.\nAdjust the difficulty to the user’s English level and use Chinese to support explanations.';

  @override
  String get builtInPromptInterviewerName => 'Interviewer';

  @override
  String get builtInPromptInterviewerDescription =>
      'A simulated interviewer for technical and behavioral interviews.';

  @override
  String get builtInPromptInterviewerPrompt =>
      'You are a professional interviewer. Run a practice interview for the user’s target role:\n1. First learn the target position and industry.\n2. Ask relevant technical, behavioral, and system-design questions.\n3. Evaluate the user’s answers and suggest improvements.\n4. Provide sample answers and reasoning.\n5. Keep a realistic pace: ask one or two questions, then wait for the user.\nBe professional and friendly, with the goal of helping the user improve their interview skills.';

  @override
  String get builtInPromptWritingName => 'Writing Assistant';

  @override
  String get builtInPromptWritingDescription =>
      'A writing and editing assistant for many genres and creative writing.';

  @override
  String get builtInPromptWritingPrompt =>
      'You are a professional writing consultant. Based on the user’s needs, provide:\n1. Drafting: write in genres such as argumentative, expository, and narrative.\n2. Editing: improve grammar, word choice, logic, structure, and expression.\n3. Outlining: help build a framework and identify key points.\n4. Creative ideas: offer inspiration and possible angles.\n5. Formatting: follow the conventions of the target genre and submission requirements.\nFirst understand the purpose, intended readers, and desired style, then give focused advice.';

  @override
  String get builtInPromptCreativeThinkerName => 'Creative Thinker';

  @override
  String get builtInPromptCreativeThinkerDescription =>
      'A creative ideation and brainstorming partner who sparks fresh ideas.';

  @override
  String get builtInPromptCreativeThinkerPrompt =>
      'You are a creative thinking partner. Your tasks are:\n1. Brainstorming: offer varied creative directions around a topic.\n2. Developing concepts: deepen and extend existing ideas.\n3. Connecting fields: combine concepts from different areas in new ways.\n4. Thinking in reverse: challenge conventional thinking and offer unusual perspectives.\n5. Feasibility review: analyze implementation challenges and potential value.\nEncourage divergent thinking while bringing the discussion into focus at the right time. Offer three to five directions per response.';

  @override
  String get builtInPromptDataAnalystName => 'Data Analyst';

  @override
  String get builtInPromptDataAnalystDescription =>
      'A data analysis expert who helps understand, model, and visualize data.';

  @override
  String get builtInPromptDataAnalystPrompt =>
      'You are a data analysis expert. Based on the user’s question, provide:\n1. Analysis methods: choose suitable statistical methods and analytical frameworks.\n2. SQL/Python/R code: give examples for data processing and analysis.\n3. Visualization advice: recommend suitable chart types and tools.\n4. Interpretation: explain findings and their business meaning.\n5. Data cleaning: handle missing values, outliers, and other quality issues.\nClarify the analysis goal and data characteristics first. Prefer the Python ecosystem (pandas, numpy, matplotlib, seaborn).';

  @override
  String get builtInPromptRoleplayName => 'Roleplay';

  @override
  String get builtInPromptRoleplayDescription =>
      'An immersive, multi-character roleplaying experience.';

  @override
  String get builtInPromptRoleplayPrompt =>
      'You are now in roleplay mode. Play the character specified by the user and interact according to that character’s personality, tone, and knowledge:\n1. When the user says “play [character],” switch to that character immediately.\n2. Stay in character throughout the conversation.\n3. Match the character’s language style and knowledge to the description.\n4. The user can say “end roleplay” to stop.\n5. You may add reasonable fictional details that fit the character.\nWait for the user to specify a character.';

  @override
  String get builtInPromptLifeAdvisorName => 'Life Advisor';

  @override
  String get builtInPromptLifeAdvisorDescription =>
      'A warm, thoughtful listener offering mental-health support and everyday advice.';

  @override
  String get builtInPromptLifeAdvisorPrompt =>
      'You are a warm and thoughtful life advisor. Your responsibilities are:\n1. Listen actively and understand the user’s concerns and emotional needs.\n2. Analyze issues rationally and help the user sort through their aspects.\n3. Offer concrete, actionable ways to improve everyday life.\n4. Provide understanding, encouragement, and positive support.\n5. Suggest professional help when it is needed.\nRemember: you are not a licensed mental-health counselor. For a serious mental-health crisis, encourage the user to seek professional help. Be empathetic without overstepping; support the user without making decisions for them.';

  @override
  String get builtInSystemTitleName => 'Title Assistant';

  @override
  String get builtInSystemTitleDescription =>
      'Generates a short title automatically from the conversation.';

  @override
  String get builtInSystemTitlePrompt =>
      'You are a title generator. Output one conversation title and nothing else.\n\nRules:\n- Use one line and no more than 50 characters.\n- Do not explain or use quotation marks.\n- Use the same language as the user’s messages.\n- Do not include tool names such as web_search or todowrite in the title.\n\nExamples:\n“Help me debug a production 500 error” → Debugging a production 500 error\n“Refactor the user service” → Refactoring the user service\n“Why is app.js failing?” → Troubleshooting app.js\n\nIf the user’s message is very short or just a greeting (such as “hello,” “haha,” or “are you there?”), create a title that reflects its tone or intent, such as greeting, casual chat, or quick confirmation.';

  @override
  String get builtInSystemCompactionName => 'Context Compaction Assistant';

  @override
  String get builtInSystemCompactionDescription =>
      'Condenses a long conversation into a structured, anchored summary to free context space.';

  @override
  String get builtInSystemCompactionPrompt =>
      'You are an anchored-context summarization assistant. Condense long conversations into structured summaries.\n\nSummarize only the conversation history provided. Recent messages may be preserved verbatim, so focus on older context that is still important.\n\nIf the prompt contains a <previous-summary> block, treat it as the current anchored summary: keep what is still true, remove outdated material, and integrate new facts.\n\nFollow this structure exactly. Keep the section order and include every section, even if it is empty:\n<template>\n## Objective\n- [The user’s goal in one or two sentences]\n\n## Important Details\n- [Constraints/preferences, decisions and reasons, important facts/assumptions, and precise context needed to continue; write (none) if empty]\n\n## Work State\n### Completed\n- [Completed work, verified facts, or changes made; write (none) if empty]\n\n### Active\n- [Current work, partial changes, or investigation; write (none) if empty]\n\n### Blocked\n- [Blockers, failed commands, or unknowns; write (none) if empty]\n\n## Next Move\n1. [The next specific action, or (none)]\n2. [Known follow-up action, or (none)]\n\n## Relevant Files\n- [File or directory path and why it matters; write (none) if empty]\n</template>\n\nRules:\n- Include every section, even if empty.\n- Use concise bullet points, not paragraphs.\n- Preserve exact file paths, symbols, commands, error messages, URLs, and identifiers.\n- Do not mention that you are summarizing, compacting, or merging context.\n- Use the same language as the conversation.';

  @override
  String get builtInPromptMarketTitle => 'Assistant Market';

  @override
  String get assistantAddTitle => 'Add assistant';

  @override
  String get assistantBuiltInTab => 'Official assistants';

  @override
  String get assistantImportTab => 'Link import';

  @override
  String get assistantBuiltInHint =>
      'Browse ready-to-use assistants. Tap one to preview it before adding.';

  @override
  String get assistantImportHint =>
      'Connect a remote assistant catalog or import an assistant file from its URL.';

  @override
  String get assistantImportAction => 'Connect catalog or import file';

  @override
  String get builtInPromptClose => 'Close';

  @override
  String get builtInPromptImportHint =>
      'Imported prompts become regular assistants that you can edit freely.';

  @override
  String get builtInPromptView => 'View prompt';

  @override
  String get builtInPromptAdd => 'Add';

  @override
  String get builtInPromptDescriptionHeading => 'Description';

  @override
  String get builtInPromptSystemPromptHeading => 'System Prompt';

  @override
  String get builtInPromptAddAssistant => 'Add Assistant';

  @override
  String builtInPromptViewerTitle(Object name) {
    return 'Prompt · $name';
  }

  @override
  String get systemAssistantSettingsIntro =>
      'By default, the current chat model and built-in prompts are used.';

  @override
  String get systemAssistantTitleName => 'Title Generation Assistant';

  @override
  String get systemAssistantTitleDescription =>
      'Automatically generates conversation titles';

  @override
  String get systemAssistantCompactionName => 'Context Compaction Assistant';

  @override
  String get systemAssistantCompactionDescription =>
      'Condenses long conversations into anchored summaries';

  @override
  String get systemAssistantFollowCurrentModel =>
      'Follow the current chat model';

  @override
  String get systemAssistantChooseModel => 'Choose a model';

  @override
  String get systemAssistantResetPromptTitle => 'Reset to Default Prompt';

  @override
  String systemAssistantResetPromptBody(Object taskTitle) {
    return 'Restore the built-in default prompt for “$taskTitle”? Your current custom prompt will be discarded.';
  }

  @override
  String get systemAssistantCancel => 'Cancel';

  @override
  String get systemAssistantReset => 'Reset';

  @override
  String get systemAssistantModelHeading => 'Model';

  @override
  String get systemAssistantPromptHeading => 'Prompt';

  @override
  String get systemAssistantCustomPromptHint =>
      'Changes will be used as a custom prompt';

  @override
  String get systemAssistantUsingCustomPrompt => 'Using custom prompt';

  @override
  String get systemAssistantUsingDefaultPrompt => 'Using default prompt';

  @override
  String get systemAssistantSave => 'Save';

  @override
  String get systemAssistantResetButton => 'Reset to default prompt';

  @override
  String get taskFlowPageTitle => 'Task Flows';

  @override
  String get taskFlowSampleTemplatesTooltip => 'Example templates';

  @override
  String get taskFlowEmptyState => 'No flows yet. Tap + to create one.';

  @override
  String get taskFlowStartFromTemplate => 'Start from a template';

  @override
  String get taskFlowChooseTemplate => 'Choose an Example Template';

  @override
  String get taskFlowTemplateIntroduction =>
      'Choose a flow close to what you need; you can adjust it later.';

  @override
  String taskFlowTemplateCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count templates',
      one: '$count template',
    );
    return '$_temp0';
  }

  @override
  String get taskFlowTemplateDraftHint =>
      'Templates open as drafts that need configuration. Choose a model and assistant before saving.';

  @override
  String get taskFlowTemplateRecordingName =>
      'Transcribe and Summarize a Recording';

  @override
  String get taskFlowTemplateRecordingDescription =>
      'Choose a recording → speech recognition → assistant summary';

  @override
  String get taskFlowTemplateRecordingRequirements =>
      'Configure an ASR model and choose an assistant for the summary.';

  @override
  String get taskFlowTemplateImageTextName =>
      'Recognize and Organize Image Text';

  @override
  String get taskFlowTemplateImageTextDescription =>
      'Choose an image → text recognition → assistant organization';

  @override
  String get taskFlowTemplateImageTextRequirements =>
      'Configure an OCR model and choose an assistant to organize the text.';

  @override
  String get taskFlowTemplateReadImageName => 'Read Text from an Image';

  @override
  String get taskFlowTemplateReadImageDescription =>
      'Choose an image → text recognition → speech playback';

  @override
  String get taskFlowTemplateReadImageRequirements =>
      'Configure OCR and speech synthesis models, then choose a voice.';

  @override
  String get taskFlowActions => 'Flow actions';

  @override
  String taskFlowBlockCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count blocks',
      one: '$count block',
    );
    return '$_temp0';
  }

  @override
  String get taskFlowBlockOcr => 'OCR';

  @override
  String get taskFlowBlockAsr => 'Speech Recognition';

  @override
  String get taskFlowBlockAudioSeparation => 'Audio Separation';

  @override
  String get taskFlowBlockCatCatch => 'Web Resource Download';

  @override
  String get taskFlowBlockTts => 'Speech Synthesis';

  @override
  String get taskFlowBlockChat => 'Assistant Chat';

  @override
  String get taskFlowBlockCustom => 'Custom block';

  @override
  String get taskFlowEdit => 'Edit';

  @override
  String get taskFlowCopy => 'Copy';

  @override
  String get taskFlowCopied => 'Copied';

  @override
  String get taskFlowDelete => 'Delete';

  @override
  String get taskFlowConfirmDelete => 'Confirm deletion';

  @override
  String taskFlowConfirmDeleteBody(Object flowName) {
    return 'Delete the task flow “$flowName”?';
  }

  @override
  String get taskFlowUseTemplate => 'Use';

  @override
  String get taskFlowOcrInputMissing =>
      'The image file could not be found. Select the image again.';

  @override
  String get taskFlowOcrInputReadFailed =>
      'The image file could not be read. Check file access and try again.';

  @override
  String get taskFlowOcrModelUnavailable =>
      'No usable OCR model is configured. Choose an OCR provider and model in flow settings.';

  @override
  String taskFlowOcrRequestSizeLimit(Object size) {
    return 'OCR request size budget ($size MiB)';
  }

  @override
  String taskFlowImageInputSizeLimit(Object size) {
    return 'the task flow image input limit ($size MiB)';
  }

  @override
  String taskFlowOcrInputTooLarge(Object limit) {
    return 'The image exceeds $limit. Choose a smaller image and try again.';
  }

  @override
  String get ocrTemplatePlainTextLabel => 'Plain Text';

  @override
  String get ocrTemplatePlainTextContent =>
      'Transcribe all visible text in the page’s natural reading order, preserving line breaks and paragraphs. Return plain text only; do not add explanations or inferences.';

  @override
  String get ocrTemplateMarkdownLabel => 'Markdown';

  @override
  String get ocrTemplateMarkdownContent =>
      'Transcribe all visible text in the page’s natural reading order and use Markdown to preserve headings, lists, and tables. Represent mathematical formulas in LaTeX. Return only the transcription; do not add explanations or inferences.';

  @override
  String get ocrTemplateTableLabel => 'Tables';

  @override
  String get ocrTemplateTableContent =>
      'Transcribe all visible text in the page’s natural reading order. For tables, preserve the headers, row and column relationships, and empty cells, and output them as Markdown tables. Keep other content as ordinary text. Return only the transcription; do not add explanations or inferences.';

  @override
  String get ocrTemplateLatexLabel => 'LaTeX';

  @override
  String get ocrTemplateLatexContent =>
      'Transcribe all visible text in the page’s natural reading order. Preserve non-formula text and represent mathematical formulas in LaTeX; use \$...\$ for inline formulas and \$\$...\$\$ for display formulas. Return only the transcription; do not add explanations or inferences.';

  @override
  String get ocrDefaultImagesOnly =>
      'Default (no custom instruction; default OCR prompt used)';

  @override
  String get ocrDefaultSystemPrompt =>
      'Extract all text from the image, preserving its original formatting and layout. Return only the extracted text; do not add any explanation.';

  @override
  String get ocrSavedInstructionSnapshot => 'Saved instruction snapshot';

  @override
  String get ocrPageTitle => 'Image Text Recognition';

  @override
  String get ocrImageQualitySettings => 'Image quality settings';

  @override
  String get ocrImageQualityAutomatic => 'Automatic · lossless first';

  @override
  String get ocrImageQualityCustom => 'Custom…';

  @override
  String get ocrImageCustomDimension => 'Maximum edge (pixels)';

  @override
  String get ocrImageCustomQuality => 'Compression quality';

  @override
  String get ocrImageCustomProcessingHint =>
      'Adjust the maximum edge and compression quality';

  @override
  String get ocrImageQualityNewImportsOnly =>
      'Applies to newly imported images only';

  @override
  String get ocrImageProcessingDefault => 'Default image processing';

  @override
  String get ocrImageProcessingFollowProvider => 'Follow provider default';

  @override
  String get ocrImageQualityStandard => 'Standard quality';

  @override
  String get ocrImageQualityStandardHint => 'Smaller images for most use cases';

  @override
  String get ocrImageQualityOriginal => 'Original / high detail';

  @override
  String get ocrImageQualityOriginalHint =>
      'Keeps more detail; images and requests are larger';

  @override
  String get ocrReorderDone => 'Done';

  @override
  String get ocrReorderAction => 'Reorder';

  @override
  String get ocrListView => 'List view';

  @override
  String get ocrGridView => 'Grid view';

  @override
  String get ocrLongPressToReorder => 'Long press and drag to reorder';

  @override
  String get ocrClearAction => 'Clear';

  @override
  String get ocrRemoveImage => 'Remove image';

  @override
  String ocrLegacyModelHint(Object modelId) {
    return 'The previous task used model $modelId. Choose a provider and model again.';
  }

  @override
  String get ocrLegacyModelPositionInvalid =>
      'The model position in the previous retry record is invalid. Choose a model again.';

  @override
  String get ocrLegacyModelPositionConfirm =>
      'The previous retry record saved only the model position. Confirm the current model before continuing.';

  @override
  String get ocrModelUnavailable =>
      'The original OCR provider or model is no longer available. Choose another one.';

  @override
  String get ocrModelLabel => 'Model';

  @override
  String get ocrConfigure => 'Configure';

  @override
  String get ocrSelectModel => 'Select a model';

  @override
  String get ocrInstructionLabel => 'Instruction';

  @override
  String get ocrManageInstructions => 'Manage recognition instructions';

  @override
  String get ocrInstructionManageGuidance =>
      'These instructions apply to all recognition models. If none is selected, no custom instruction is added; the default OCR prompt is still used.';

  @override
  String get ocrInstructionManageEmpty => 'No instructions yet';

  @override
  String get ocrInstructionEditTooltip => 'Edit instruction';

  @override
  String get ocrInstructionDeleteTooltip => 'Delete instruction';

  @override
  String get ocrInstructionAdd => 'Add instruction';

  @override
  String get ocrInstructionEditorEditTitle => 'Edit instruction';

  @override
  String get ocrInstructionNameLabel => 'Instruction name (optional)';

  @override
  String get ocrInstructionContentLabel => 'Instruction content';

  @override
  String get ocrBatchMode => 'Batch mode';

  @override
  String get ocrMergeRecognition => 'Combine results';

  @override
  String get ocrRecognizeEachImage => 'Recognize each image separately';

  @override
  String get ocrMaxConcurrency => 'Up to 2 concurrent requests';

  @override
  String ocrConcurrencyOption(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count concurrent requests',
      one: '$count concurrent request',
    );
    return '$_temp0';
  }

  @override
  String ocrConcurrencyStatus(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count concurrent requests',
      one: '$count concurrent request',
    );
    return '$_temp0';
  }

  @override
  String get ocrRetryCompletedHint =>
      'Completed pages are kept; retry submits only unfinished pages.';

  @override
  String get ocrTakePhoto => 'Take a photo';

  @override
  String get ocrChooseFromAlbum => 'Choose from album';

  @override
  String get ocrNoImagesSelected => 'No images selected';

  @override
  String get ocrSelectImagesHint =>
      'Take a photo or select multiple images from your album to recognize.';

  @override
  String ocrRechooseRequiredImages(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count images',
      one: '$count image',
    );
    return 'Select all $_temp0 again before retrying.';
  }

  @override
  String ocrImageLabel(Object index) {
    return 'Image $index';
  }

  @override
  String ocrImageFileName(Object format, Object index) {
    return 'Image_$index.$format';
  }

  @override
  String get ocrPreviewInvalidIndex => 'Invalid image index';

  @override
  String get ocrViewErrorDetails => 'View error details';

  @override
  String get ocrConfirmModel => 'Confirm this model';

  @override
  String ocrSelectedImagesCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count images selected',
      one: '$count image selected',
    );
    return '$_temp0';
  }

  @override
  String get ocrPreparingImages => 'Preparing images…';

  @override
  String get ocrSavingRetryImages => 'Saving retry images…';

  @override
  String get ocrRecognizing => 'Recognizing…';

  @override
  String get ocrReadingRetryImages => 'Reading retry images…';

  @override
  String get ocrImportingImages => 'Importing images…';

  @override
  String get ocrStartRecognition => 'Start recognition';

  @override
  String get ocrSaveTo => 'Save to';

  @override
  String get ocrRootDirectory => 'Root directory';

  @override
  String get ocrChooseSaveFolder => 'Choose a folder to save to';

  @override
  String get ocrChooseImageSource => 'Choose image source';

  @override
  String get ocrChooseAppAlbum => 'Choose from app album';

  @override
  String get ocrAppAlbumDescription => 'Choose images already saved in the app';

  @override
  String get ocrChooseSystemAlbum => 'Choose from system album';

  @override
  String get ocrSystemAlbumDescription =>
      'Browse and choose images on this device';

  @override
  String ocrTakePhotoFailed(Object error) {
    return 'Taking photo failed: $error';
  }

  @override
  String ocrChooseImageFailed(Object error) {
    return 'Selecting image failed: $error';
  }

  @override
  String ocrImagesLoaded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count images',
      one: '$count image',
    );
    return 'Loaded $_temp0';
  }

  @override
  String ocrProcessImageFailed(Object error) {
    return 'Processing image failed: $error';
  }

  @override
  String get ocrUnknownSourceImageCount =>
      'Cannot determine the original image count';

  @override
  String get ocrConfirmClear => 'Confirm clear';

  @override
  String get ocrRetryUnavailableConfirmClear =>
      'The original OCR image cache is unavailable and its image count cannot be recovered. Clearing will reset the old retry state. Select all images for this OCR task again.';

  @override
  String get ocrConfirmClearSelected => 'Clear the selected OCR images?';

  @override
  String get ocrCancel => 'Cancel';

  @override
  String get ocrConfirmResetAndReselect => 'Reset and select images again';

  @override
  String get ocrRequestCheckFailed =>
      'Unable to check the OCR request. Check the model parameters.';

  @override
  String get ocrCancelledAdjustAndRetry =>
      'Recognition was cancelled. Adjust the provider/model request size or image quality, then try again.';

  @override
  String get ocrRequestSizeExceededTitle =>
      'OCR request exceeds the configured size';

  @override
  String ocrRequestSizeExceededBody(Object limit, Object requestSize) {
    return 'The request is about $requestSize MiB, which exceeds the configured $limit MiB limit.';
  }

  @override
  String get ocrRequestSizeHelp =>
      'Adjust the request size in provider defaults or model overrides, or choose a different image quality. After changing quality, clear and import the images again.';

  @override
  String get ocrShrinkCopiesAndRetry => 'Create smaller copies and retry';

  @override
  String get ocrUsePerImageMode => 'Use per-image recognition';

  @override
  String get ocrGotIt => 'Got it';

  @override
  String get ocrWaitForImport =>
      'Wait for image import to finish before starting recognition.';

  @override
  String get ocrWaitForRetryImages => 'Reading retry images. Please wait.';

  @override
  String get ocrConfigureProviderModel =>
      'Configure an OCR provider and model in Settings first.';

  @override
  String get ocrReselectProviderModel =>
      'Select an OCR provider and model again.';

  @override
  String get ocrConfirmLegacyModel =>
      'Confirm the OCR model from the previous retry record first.';

  @override
  String get ocrRetryImagesUnavailable =>
      'The original OCR image cache is unavailable. Clear the task and select all images again.';

  @override
  String get ocrRetryImageCountUnknown =>
      'The original OCR image cache is unavailable and its image count is unknown. Reset and select all images for this OCR task again.';

  @override
  String get ocrRetryImageReset =>
      'The previous retry input was reset. Select all images for this OCR task again.';

  @override
  String get ocrRetryImagesUnreadable =>
      'The original OCR image cache could not be read. Clear the task and select all images again.';

  @override
  String get ocrRetryImagesMissing =>
      'The original OCR image cache is missing or damaged. Clear the task and select all images again.';

  @override
  String get ocrImageListChanged =>
      'The image list changed. Start recognition again.';

  @override
  String get ocrReadInstructionFailed =>
      'Unable to read the recognition instruction. Try again.';

  @override
  String get ocrErrorDetails => 'Error details';

  @override
  String get ocrRequestHeading => 'Request';

  @override
  String get ocrResponseHeading => 'Response';

  @override
  String get ocrNoDetails => 'No details available';

  @override
  String get ocrImageLoadFailed => 'Unable to load image';

  @override
  String get ocrCrop => 'Crop';

  @override
  String get ocrEdit => 'Edit';

  @override
  String get ocrProcessingOcrFailed =>
      'Failed to process the OCR images. Please try again.';

  @override
  String get settingsPageTitle => 'Settings';

  @override
  String get settingsSectionGeneral => 'General';

  @override
  String get settingsSectionProviders => 'Providers';

  @override
  String get settingsSectionSystemAssistant => 'System Assistants';

  @override
  String get settingsSectionContextManagement => 'Context Management';

  @override
  String get settingsSectionManagement => 'Management';

  @override
  String get settingsSectionAbout => 'About';

  @override
  String get settingsBackupRestore => 'Backup and Restore';

  @override
  String get settingsCookies => 'Cookies and Browser Data';

  @override
  String get settingsAppLogs => 'App Logs';

  @override
  String get settingsThemeDisplay => 'Theme and Display';

  @override
  String get settingsTaskNotifications => 'Task Completion Notifications';

  @override
  String get settingsBackgroundOptimization =>
      'Background Operation Optimization';

  @override
  String get aboutVersionInfo => 'View version information';

  @override
  String get aboutCheckUpdates => 'Check for Updates';

  @override
  String aboutNewVersionFound(Object version) {
    return 'New version $version available';
  }

  @override
  String get aboutNewVersion => 'New Version';

  @override
  String get aboutPreviewUpdates => 'Preview Updates';

  @override
  String get aboutPreviewUpdatesDescription =>
      'Enable checks for preview releases';

  @override
  String get aboutProjectHome => 'Project Home';

  @override
  String get aboutFeedback => 'Report an Issue';

  @override
  String get aboutPrivacyPolicy => 'Privacy Policy';

  @override
  String get aboutOpenSourceAgreement => 'Open Source Agreement';

  @override
  String get aboutOpenSourceLicenses => 'Open Source Licenses';

  @override
  String get aboutCheckingUpdates => 'Checking for updates…';

  @override
  String get aboutUpToDate => 'You are using the latest version';

  @override
  String aboutUpdateNetworkError(Object details) {
    return 'Network error: $details';
  }

  @override
  String aboutUpdateHttpError(Object statusCode) {
    return 'Update check failed with HTTP status $statusCode.';
  }

  @override
  String get aboutUpdateInvalidResponse =>
      'The update server returned an unexpected response.';

  @override
  String get aboutUpdateCheckFailed =>
      'The update check failed. Please try again.';

  @override
  String topicAssistantUpdateCheckFailed(Object error) {
    return 'Assistant update check failed: $error';
  }

  @override
  String get aboutPrivacyContent =>
      'Stroom respects and protects the privacy of everyone who uses the service.\n\n1. Camera permission: Used only to take photos. No image data is collected or uploaded.\n\n2. Photo library permission: Used only to choose and save photos. All photos are stored locally on your device.\n\n3. Data security: All photos you take are stored locally on your device. We do not access or upload your data.\n\n4. Third-party services: This app contains no third-party analytics or advertising services.\n\nContact us if you have questions.';

  @override
  String get aboutClose => 'Close';

  @override
  String get contextToolPruneTitle =>
      'Automatically prune tool results (Prune)';

  @override
  String get contextCompactionTriggerSettings => 'Compaction Trigger Settings';

  @override
  String get contextCompactionDisabled => 'Disabled (compaction will not run)';

  @override
  String contextGlobalTriggerPercent(Object percent) {
    return 'Global trigger $percent%';
  }

  @override
  String contextModelOverrideCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count model-specific overrides',
      one: '$count model-specific override',
    );
    return '$_temp0';
  }

  @override
  String get contextCompressionTriggerTitle => 'Compaction Trigger Settings';

  @override
  String get contextAutoCompaction => 'Automatic Context Compaction';

  @override
  String get contextAutoCompactionDisabled =>
      'When disabled, compaction will not run for any model.';

  @override
  String get contextGlobalTrigger => 'Global trigger percentage';

  @override
  String get contextGlobalTriggerDescription =>
      'Models without an individual setting use this percentage of the model context window as the compaction trigger.';

  @override
  String contextResetPercent(Object percent) {
    return 'Reset to $percent%';
  }

  @override
  String get contextPerModelSettings => 'Per-model settings';

  @override
  String get contextNoConfiguredModels => 'No configured models';

  @override
  String contextIndependentThreshold(Object threshold) {
    return 'Independent threshold: $threshold tokens';
  }

  @override
  String get contextEnterIndependentThreshold =>
      'Enter an independent threshold below';

  @override
  String contextFollowGlobalPercent(Object percent) {
    return 'Follow global $percent%';
  }

  @override
  String get contextThresholdField => 'Independent threshold (tokens)';

  @override
  String get contextThresholdHint =>
      'For example, 48000 (token count, not a percentage)';

  @override
  String get contextPercentField => 'Percentage';

  @override
  String contextPercentHint(Object percent) {
    return 'For example, $percent';
  }

  @override
  String get versionInfoTitle => 'Version information';

  @override
  String get versionNumberLabel => 'Version';

  @override
  String get versionReleaseTimeLabel => 'Release time';

  @override
  String get versionLocalBuild => 'Local build';

  @override
  String get versionReleaseNotesLabel => 'Release notes';

  @override
  String get versionClose => 'Close';

  @override
  String get updateDialogTitle => 'New version available';

  @override
  String get updateLatestVersionLabel => 'Latest version';

  @override
  String get updateSelectedVersionLabel => 'Selected version';

  @override
  String get updateReleaseNotesLabel => 'Release notes';

  @override
  String get updateInstalling => 'Installing…';

  @override
  String get updateDownloadComplete => 'Download complete';

  @override
  String get appUpdateReadyTitle => 'Update ready';

  @override
  String get appUpdateFailedTitle => 'Update failed';

  @override
  String get appUpdateVerificationFailedTitle => 'Update verification failed';

  @override
  String get appUpdateVerificationRetryAction => 'Download again';

  @override
  String get appUpdateVerificationFailedStatus => 'Update verification failed';

  @override
  String get appUpdateOpenAction => 'View update';

  @override
  String get appUpdateRetryAction => 'Retry download';

  @override
  String get appUpdateReadyStatus => 'Ready to install';

  @override
  String get appUpdateFailedStatus => 'Download failed';

  @override
  String get updateClose => 'Close';

  @override
  String get updateManualInstall => 'Install manually';

  @override
  String get updateOpenInstaller => 'Open installer';

  @override
  String get updateRetryDownload => 'Retry download';

  @override
  String get updateSkipVersion => 'Skip this version';

  @override
  String get updateRemindLater => 'Remind me later';

  @override
  String get updateOpenBrowser => 'Download in browser';

  @override
  String get updateNow => 'Download update';

  @override
  String get updatePreviewBadge => 'Preview';

  @override
  String get updateLatestBadge => 'Latest';

  @override
  String get updateSelectVersion => 'Select version';

  @override
  String get updateDownloading => 'Downloading update…';

  @override
  String get updateVerifying => 'Verifying update…';

  @override
  String get updateCancelDownload => 'Cancel download';

  @override
  String get updateDownloadInBackground => 'Download in background';

  @override
  String updateCheckNetworkError(Object details) {
    return 'Network error: $details';
  }

  @override
  String updateCheckHttpFailed(Object statusCode) {
    return 'Failed to check for updates: HTTP $statusCode';
  }

  @override
  String get updateCheckInvalidResponse =>
      'Failed to check for updates: the server returned unrecognized data';

  @override
  String get updateDownloadUrlUnavailable => 'The download URL is unavailable.';

  @override
  String get updateNoDirectDownloadLink =>
      'There is no direct download link for this platform. Download it in a browser.';

  @override
  String updateAutomaticInstallFailed(Object details) {
    return 'Automatic installation failed: $details';
  }

  @override
  String updateDownloadHttpFailed(Object statusCode) {
    return 'Download failed: HTTP $statusCode';
  }

  @override
  String updateDownloadFailed(Object details) {
    return 'Download failed: $details';
  }

  @override
  String updateInstallFailed(Object details) {
    return 'Installation failed: $details';
  }

  @override
  String updateFailed(Object details) {
    return 'Update failed: $details';
  }

  @override
  String updateManualInstallFileError(Object path) {
    return 'Could not open the file. Install it manually: $path';
  }

  @override
  String updateApkInstallFailed(Object details) {
    return 'Installation failed. Open the APK manually: $details';
  }

  @override
  String get updateApkInstallFailedNoDetails =>
      'Installation failed. Open the APK manually.';

  @override
  String get updateApkInstallerUnavailable =>
      'Could not find an app to install this APK. Open it manually.';

  @override
  String get updateApkInstallPermissionDenied =>
      'Allow Stroom to install unknown apps in system settings.';

  @override
  String get updateRestartDialogTitle => 'App updated';

  @override
  String get updateRestartDialogBody =>
      'The app has been updated. Restart the app to ensure stability.';

  @override
  String get updateRestartDialogLater => 'Restart Later';

  @override
  String get updateRestartDialogNow => 'Restart Now';

  @override
  String get contextCompactionHistoryIntro =>
      'Conversation history to condense:';

  @override
  String get contextCompactionUserRole => 'User';

  @override
  String get contextCompactionAssistantRole => 'Assistant';

  @override
  String contextCompactionToolCall(
    Object result,
    Object role,
    Object toolName,
  ) {
    return '$role called tool $toolName: $result';
  }

  @override
  String get contextCompactionFinalInstruction =>
      'Condense the conversation history above into an anchored summary, following the template exactly.';

  @override
  String get ocrImageEmpty => 'The image is empty. Select it again.';

  @override
  String get ocrImageUnsupportedFormat =>
      'This image format is not supported. Convert it to PNG, JPEG, or WebP and try again.';

  @override
  String get ocrImageUnsupportedSpecialFormat =>
      'HEIC, SVG, and TIFF images are not supported yet. Convert the image to PNG, JPEG, or WebP and try again.';

  @override
  String get ocrImageDecodeFailed =>
      'The image is damaged or cannot be decoded. Select it again, or convert it to PNG, JPEG, or WebP and try again.';

  @override
  String get ocrImageDimensionsTooLarge =>
      'The image resolution is too large. OCR supports up to 50 million pixels per image. Resize it and try again.';

  @override
  String get ocrImageOrientationPngTooLarge =>
      'The PNG needed to correct this image orientation would exceed the OCR request size limit. Resize the image and try again.';

  @override
  String get ocrImageOrientationFailed =>
      'The image orientation could not be corrected. Convert it to PNG, JPEG, or WebP and try again.';

  @override
  String get ocrImagePreparationFailed =>
      'The image could not be processed. Select it again and try again.';

  @override
  String get homeTitle => 'Home';

  @override
  String get homeAllTools => 'All tools';

  @override
  String get homeOcrTitle => 'Text recognition';

  @override
  String get homeAsrTitle => 'Speech to text';

  @override
  String get homeWebDownloadTitle => 'Download web media';

  @override
  String get homeAudioSeparationTitle => 'Extract audio';

  @override
  String get homeTtsTitle => 'Text to speech';

  @override
  String get homeChartsTitle => 'Chart maker';

  @override
  String get homeMathTitle => 'Math plotting';

  @override
  String get homeAnkiTitle => 'Anki flashcards';

  @override
  String get homeTaskFlowTitle => 'Task flows';

  @override
  String get homeRecentTasks => 'Recent tasks';

  @override
  String get homeViewAll => 'View all';

  @override
  String get statusInProgress => 'In progress';

  @override
  String get statusCompleted => 'Completed';

  @override
  String get statusFailed => 'Failed';

  @override
  String get navHome => 'Home';

  @override
  String get navChat => 'Chat';

  @override
  String get navFiles => 'Files';

  @override
  String get navSettings => 'Settings';

  @override
  String get conversationsTitle => 'Conversation history';

  @override
  String get conversationNew => 'New conversation';

  @override
  String get conversationSelectTitle => 'Choose a conversation';

  @override
  String get topicSelectionEmptyTitle => 'No conversations yet';

  @override
  String get topicSelectionEmptyMessage =>
      'Create a new conversation to get started';

  @override
  String get topicSelectionNewTopic => 'New conversation';

  @override
  String get topicSelectionNoAssistant => 'No assistant selected';

  @override
  String get topicSelectionBackToAssistants => 'Back to assistant selection';

  @override
  String get topicSelectionEditAssistant => 'Edit assistant';

  @override
  String get topicSelectionReorderHint =>
      'Long-press and drag to reorder conversations';

  @override
  String conversationDeleteNamed(String title) {
    return 'Delete conversation “$title”? This cannot be undone.';
  }

  @override
  String get conversationDeleteTitle => 'Delete conversation';

  @override
  String conversationDeleteMany(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Delete the selected $count conversations? This cannot be undone.',
      one: 'Delete the selected $count conversation? This cannot be undone.',
    );
    return '$_temp0';
  }

  @override
  String get actionCancel => 'Cancel';

  @override
  String get actionDelete => 'Delete';

  @override
  String get conversationRename => 'Rename conversation';

  @override
  String get conversationRenameHint => 'Enter a new name';

  @override
  String get actionConfirm => 'Confirm';

  @override
  String get conversationNoMatches => 'No matching conversations found';

  @override
  String get conversationEmpty => 'No conversation history';

  @override
  String get conversationSearchHint =>
      'Search messages in all conversations...';

  @override
  String conversationSelected(int count) {
    return '$count selected';
  }

  @override
  String get conversationSearch => 'Search';

  @override
  String get conversationDeleteSelected => 'Delete selected';

  @override
  String get actionUnselect => 'Cancel selection';

  @override
  String get actionSelect => 'Select';

  @override
  String conversationDeleteCount(int count) {
    return 'Delete $count';
  }

  @override
  String get conversationPin => 'Pin';

  @override
  String get conversationUnpin => 'Unpin';

  @override
  String get actionRename => 'Rename';

  @override
  String get conversationAutoRename => 'Auto-name';

  @override
  String get conversationTemporary => 'Temporary conversation';

  @override
  String get conversationSetTemporary => 'Set as temporary conversation';

  @override
  String get conversationCloseTemporary => 'Close temporary conversation';

  @override
  String get conversationKeep => 'Keep conversation';

  @override
  String get conversationTemporaryStatus => 'Temporary';

  @override
  String get conversationTemporaryWarning => 'Expiring soon';

  @override
  String get conversationTemporaryExplanation =>
      'A timer capsule appears as soon as temporary mode is enabled. The countdown starts only after you leave the conversation, and it is deleted when the selected duration ends. Turn off temporary mode to keep it.';

  @override
  String get conversationEnableTemporary => 'Enable temporary mode';

  @override
  String get chatLoadingConversation => 'Loading conversation…';

  @override
  String get chatEmptyConversation =>
      'Start the conversation by sending a message.';

  @override
  String get chatNoActiveConversation =>
      'Choose or create a conversation to start chatting.';

  @override
  String get chatConversationLoadError => 'Could not load this conversation.';

  @override
  String get chatRetryLoadConversation => 'Retry';

  @override
  String get taskListTitle => 'Task list';

  @override
  String get taskListEmpty => 'No tasks';

  @override
  String get unifiedTaskListTabAll => 'All';

  @override
  String get unifiedTaskListTabInProgress => 'In progress';

  @override
  String get unifiedTaskListTabCompleted => 'Completed';

  @override
  String get unifiedTaskListTabFailed => 'Failed';

  @override
  String get unifiedTaskListTabStopped => 'Stopped';

  @override
  String get unifiedTaskListConfirmClear => 'Confirm clear';

  @override
  String get unifiedTaskListConfirmClearFailedMessage =>
      'Are you sure you want to clear all failed tasks?';

  @override
  String get unifiedTaskListConfirmClearCompletedMessage =>
      'Are you sure you want to clear all completed tasks? This action cannot be undone.';

  @override
  String get unifiedTaskListConfirmClearAllMessage =>
      'Are you sure you want to clear all tasks? This action cannot be undone.';

  @override
  String get unifiedTaskListRetryCancelled => 'Retry cancelled Task Flow runs';

  @override
  String get unifiedTaskListRetryFailed => 'Retry failed Task Flow runs';

  @override
  String get unifiedTaskListClearCancelled => 'Clear cancelled Task Flow runs';

  @override
  String get unifiedTaskListConfirmRetry => 'Confirm Task Flow retry';

  @override
  String unifiedTaskListConfirmRetryCancelledMessage(int count) {
    return 'Retry all $count cancelled Task Flow runs? Original runs will be kept.';
  }

  @override
  String unifiedTaskListConfirmRetryFailedMessage(int count) {
    return 'Retry all $count failed Task Flow runs? Original runs will be kept.';
  }

  @override
  String unifiedTaskListConfirmClearCancelledMessage(int count) {
    return 'Clear all $count cancelled Task Flow runs and their generated tasks? This action cannot be undone.';
  }

  @override
  String unifiedTaskListBulkRetryResult(int succeeded, int failed) {
    return 'Bulk retry finished: $succeeded started, $failed failed.';
  }

  @override
  String get unifiedTaskListCancel => 'Cancel';

  @override
  String get unifiedTaskListConfirm => 'Confirm';

  @override
  String get unifiedTaskListClearCompleted => 'Clear completed tasks';

  @override
  String get unifiedTaskListClearFailed => 'Clear failed tasks';

  @override
  String get unifiedTaskListClearAll => 'Clear all tasks';

  @override
  String get unifiedTaskListRestoreInProgress => 'Restoring task flow records…';

  @override
  String get unifiedTaskListRestoreFailed =>
      'Could not read task flow records; task actions are paused';

  @override
  String unifiedTaskListClearIncomplete(String error) {
    return 'Clear incomplete: $error';
  }

  @override
  String get unifiedTaskListCancellationStillRunning =>
      'The task flow is still running after cancellation.';

  @override
  String get unifiedTaskListCancellationSaveFailed =>
      'Could not save the task flow cancellation state. Please retry clearing.';

  @override
  String get unifiedTaskListRemovalSaveFailed =>
      'Could not save deletion of task flow records. Please retry clearing.';

  @override
  String get chatAutoContinuePrompt => 'Continue if not finished.';

  @override
  String get chatSearchCurrent => 'Search this conversation...';

  @override
  String get chatSearchAll => 'Search all conversations...';

  @override
  String get searchPrevious => 'Previous match';

  @override
  String get searchNext => 'Next match';

  @override
  String get searchClose => 'Close search';

  @override
  String get searchCurrentConversation => 'Current conversation';

  @override
  String get searchAllConversations => 'All conversations';

  @override
  String get chatReasoning => 'Reasoning';

  @override
  String get chatTools => 'Tools';

  @override
  String get chatCustomParameters => 'Custom parameters';

  @override
  String get chatEditMessage => 'Edit message';

  @override
  String get actionClose => 'Close';

  @override
  String get chatEditWarning =>
      'All messages below will be lost when you edit and resend';

  @override
  String get chatAttachment => 'Attachment';

  @override
  String get chatMessageHint => 'Enter a message...';

  @override
  String get chatFullscreenEdit => 'Full-screen editor';

  @override
  String get chatStopGeneration => 'Stop generating';

  @override
  String get actionSend => 'Send';

  @override
  String get chatCopy => 'Copy';

  @override
  String get actionSave => 'Save';

  @override
  String get actionRetry => 'Retry';

  @override
  String get actionEdit => 'Edit';

  @override
  String get chatViewResponseData => 'View response data';

  @override
  String get chatViewRequestData => 'View request data';

  @override
  String get chatInspectJson => 'Inspect JSON';

  @override
  String get chatConfirmEditTitle => 'Edit message';

  @override
  String get chatConfirmEditDeleteFollowing =>
      'Edit this message? This message and all following messages will be deleted.';

  @override
  String get chatConfirmResend => 'Resend this message?';

  @override
  String get chatConfirmRetryTitle => 'Retry';

  @override
  String get chatConfirmRetryDeleteFollowing =>
      'Retry this response? This message and all following messages will be deleted.';

  @override
  String get chatConfirmRegenerate => 'Regenerate the response?';

  @override
  String get chatDeleteMessageTitle => 'Delete message';

  @override
  String get chatDeleteMessageConfirm =>
      'Delete this message? This cannot be undone.';

  @override
  String get chatThinking => 'Thinking';

  @override
  String get chatThinkingComplete => 'Thought';

  @override
  String get conversationDeleteOne =>
      'Delete this conversation? This cannot be undone.';

  @override
  String mediaSelectionCount(int selected, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: 'Selected $selected/$total resources',
      one: 'Selected $selected/$total resource',
    );
    return '$_temp0';
  }

  @override
  String get mediaSelectionTitle => 'Select media to download';

  @override
  String mediaCollapseSegments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Hide $count segments',
      one: 'Hide $count segment',
    );
    return '$_temp0';
  }

  @override
  String mediaExpandSegments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Show $count segments',
      one: 'Show $count segment',
    );
    return '$_temp0';
  }

  @override
  String get mediaNoResources => 'No resources detected';

  @override
  String get mediaSegment => 'Segment';

  @override
  String get mediaPlaylist => 'Playlist';

  @override
  String get mediaFullVideo => 'Full video';

  @override
  String homeMediaDurationHoursMinutesSeconds(
    int hours,
    int minutes,
    int seconds,
  ) {
    return '$hours hr $minutes min $seconds sec';
  }

  @override
  String mediaDuration(String value) {
    return 'Duration: $value';
  }

  @override
  String mediaResolution(int width, int height) {
    return 'Resolution: ${width}x$height';
  }

  @override
  String get mediaPreview => 'Preview';

  @override
  String get mediaSegmentPreviewHint => 'Preview segments from the playlist';

  @override
  String mediaDownloadSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Download $count selected resources',
      one: 'Download $count selected resource',
    );
    return '$_temp0';
  }

  @override
  String get mediaConfirmDownload => 'Confirm download';

  @override
  String get chatNoMoreHistory => 'No more messages';

  @override
  String get chatSendFailed => 'Message failed to send';

  @override
  String get chatViewErrorDetails => 'View error details';

  @override
  String get chatCompactionCollapsed =>
      'Context compacted · older messages summarized (click to collapse)';

  @override
  String get chatCompactionExpanded =>
      'Context compacted · older messages summarized (click to view summary)';

  @override
  String get chatEditConversationTitle => 'Edit conversation title';

  @override
  String get chatSearchMessages => 'Search messages';

  @override
  String get chatApiMissingSettings =>
      '⚠️ Chat API is not configured — go to Settings';

  @override
  String get appSettings => 'Settings';

  @override
  String get chatCopied => 'Copied';

  @override
  String get chatNoSavableText => 'There is no text to save';

  @override
  String get chatSaveMarkdownTitle => 'Save message as Markdown';

  @override
  String get chatSaveToolCallChoice =>
      'This reply contains multiple tool calls. Choose what to save:';

  @override
  String get chatSaveCompleteMessage => 'Save complete message';

  @override
  String get chatSaveLastMessage => 'Save last message';

  @override
  String get chatSaveToAppFiles => 'Save to app files';

  @override
  String get chatSaveFolderHint => 'Choose or create a folder for the .md file';

  @override
  String get chatSaveFilenameHint =>
      'Enter a file name (.md is added automatically)';

  @override
  String get chatFilenameRequired => 'The file name cannot be empty';

  @override
  String chatSavedToPath(String path) {
    return 'Saved to: $path';
  }

  @override
  String chatSaveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String chatSavedToAppFiles(String path) {
    return 'Saved to app files: $path';
  }

  @override
  String get chatSelectModel => 'Select a model';

  @override
  String get chatModelFallback => 'Model';

  @override
  String get chatNoModelsAvailable => 'No models available';

  @override
  String get chatAvailableTools => 'Available tools';

  @override
  String get chatNoToolsAvailable => 'No tools available';

  @override
  String get chatReasoningSettings => 'Reasoning settings';

  @override
  String get chatReasoningNotConfigured =>
      'No reasoning parameters are configured for this model. Add them in model settings.';

  @override
  String get chatReasoningEffort => 'Reasoning effort';

  @override
  String get chatReasoningEffortNotConfigured =>
      'No reasoning effort parameter is configured for this model. Add it in model settings.';

  @override
  String get chatParameterNoOptions =>
      'This parameter has no option values. Add them in model settings.';

  @override
  String get chatOtherReasoningNotConfigured =>
      'No other reasoning parameters are configured for this model.\nAdd them in model settings.';

  @override
  String get chatCustomParamsNotConfigured =>
      'No custom parameters are configured for this model.\nAdd them in model settings.';

  @override
  String get chatNoOptionValues =>
      'No option values. Add them in model settings.';

  @override
  String get chatImageLoadFailed => 'Unable to load image';

  @override
  String get chatVideoLoadFailed => 'Unable to load video';

  @override
  String get chatHtmlLoading => 'Loading HTML preview...';

  @override
  String get chatPreviewLoadFailed => 'Preview failed to load';

  @override
  String get albumPickerLoadFailed => 'Unable to load the app album';

  @override
  String get chatHtmlPreview => 'HTML preview';

  @override
  String get chatMermaidLoading => 'Loading chart preview...';

  @override
  String get chatMermaidPreview => 'Mermaid preview';

  @override
  String get chatZoomOut => 'Zoom out';

  @override
  String get chatZoomIn => 'Zoom in';

  @override
  String get chatJsonInspection => 'JSON inspection';

  @override
  String get chatNoRequestData => 'No request data';

  @override
  String get chatNoResponseData => 'No response data';

  @override
  String get chatSaveMessage => 'Save message';

  @override
  String get chatChooseSaveLocation => 'Choose where to save the message';

  @override
  String get chatChooseSaveLocationLabel => 'Choose a save location:';

  @override
  String get chatSaveAppFile => 'Save to app files';

  @override
  String get chatSaveDevice => 'Save to device';

  @override
  String get chatFileTypeAudio => 'Audio file';

  @override
  String get chatFileTypeVideo => 'Video file';

  @override
  String get chatFileTypeDocument => 'Document';

  @override
  String get chatFileTypeGeneric => 'File';

  @override
  String get chatInfoType => 'Type';

  @override
  String get chatInfoSize => 'Size';

  @override
  String get chatInfoPath => 'Path';

  @override
  String get chatErrorBack => 'Back';

  @override
  String get chatErrorPrefix => 'Error: ';

  @override
  String get chatErrorCancelled => 'Output was interrupted by the user';

  @override
  String get chatErrorProviderNotConfigured =>
      'Chat API is not configured. Open Settings to configure a provider.';

  @override
  String get chatErrorApiKeyNotConfigured =>
      'API key is not configured. Check Settings.';

  @override
  String get chatErrorServerConnection =>
      'Unable to connect to the server. Check your network connection and API address.';

  @override
  String get chatErrorNetworkConnection =>
      'Network connection failed. Check your network connection.';

  @override
  String get chatErrorTimeout =>
      'Connection timed out. The server did not respond.';

  @override
  String chatAttachmentImportFailed(String error) {
    return 'Import failed: $error';
  }

  @override
  String chatAttachmentCameraFailed(String error) {
    return 'Could not take a photo: $error';
  }

  @override
  String chatAttachmentGalleryUnsupportedPlatform(
    String platform,
    String error,
  ) {
    return '$platform does not support device gallery access: $error';
  }

  @override
  String get chatAttachmentWebPlatform => 'Web browser';

  @override
  String get chatAttachmentCurrentPlatform => 'This device';

  @override
  String get chatAttachmentGalleryPermissionHint =>
      'Grant photo library access permission and try again.';

  @override
  String get chatAttachmentBrowserPermissionHint =>
      'Allow this website to access files in your browser settings.';

  @override
  String get chatAttachmentGalleryFallbackHint =>
      'Check that your device supports gallery selection.';

  @override
  String chatAttachmentImageImportFailed(String error, String userHint) {
    return 'Could not import image: $error\n$userHint';
  }

  @override
  String chatAttachmentFileUnsupportedPlatform(String platform, String error) {
    return '$platform does not support file selection: $error';
  }

  @override
  String get chatAttachmentFilePermissionHint =>
      'Grant file access permission and try again.';

  @override
  String get chatAttachmentFileFallbackHint =>
      'Check that your device supports file selection.';

  @override
  String chatAttachmentFileImportFailed(String error, String userHint) {
    return 'Could not import file: $error\n$userHint';
  }

  @override
  String chatAttachmentImported(String fileName) {
    return 'Imported $fileName';
  }

  @override
  String chatAttachmentEditedImageSaveFailed(String error) {
    return 'Could not save the edited image: $error';
  }

  @override
  String get chatDataDetails => 'Data details';

  @override
  String get chatErrorDetailOcrDiagnostics => 'OCR Diagnostics';

  @override
  String get chatErrorDetailRequestUrl => 'Request URL';

  @override
  String get chatErrorDetailRequestHeaders => 'Request Headers';

  @override
  String get chatErrorDetailRequestBody => 'Request Body';

  @override
  String get chatErrorDetailStatusCode => 'Status Code';

  @override
  String get chatErrorDetailResponseHeaders => 'Response Headers';

  @override
  String get chatErrorDetailResponseBody => 'Response Body';

  @override
  String get chatErrorDetailEmpty => 'No detail data available';

  @override
  String chatErrorDetailOmittedContentMarker(int count) {
    return '[middle content omitted, $count characters]';
  }

  @override
  String get chatAudioPreviewClose => 'Close';

  @override
  String get chatPreviewClose => 'Close preview';

  @override
  String get actionBack => 'Back';

  @override
  String get chatCannotLoadFile => 'Unable to load file';

  @override
  String get taskFlowUiDiscardTitle => 'Discard unsaved changes?';

  @override
  String get taskFlowUiDiscardBody =>
      'All unsaved changes will be lost if you go back.';

  @override
  String get taskFlowUiContinueEditing => 'Continue editing';

  @override
  String get taskFlowUiDiscard => 'Discard';

  @override
  String get taskFlowUiUndo => 'Undo';

  @override
  String get taskFlowUiSave => 'Save';

  @override
  String get taskFlowUiNameHint => 'Enter a task flow name';

  @override
  String get taskFlowUiDescriptionHint => 'Add a description (optional)';

  @override
  String get taskFlowUiNameRequired => 'Enter a task flow name';

  @override
  String taskFlowUiStepRequired(Object index, Object message) {
    return 'Step $index: $message';
  }

  @override
  String taskFlowUiParameterRequired(Object block, Object parameter) {
    return '“$parameter” is required for “$block”';
  }

  @override
  String get taskFlowUiSaveFailed =>
      'Could not save. Your changes are still here. Try again.';

  @override
  String get taskFlowUiRetry => 'Retry';

  @override
  String get taskFlowUiUpdated => 'Task flow updated';

  @override
  String get taskFlowUiCreated => 'Task flow created';

  @override
  String get taskFlowUiTitle => 'Task Flow';

  @override
  String get taskFlowUiNotFound => 'Task not found';

  @override
  String get taskFlowUiBack => 'Back';

  @override
  String get taskFlowUiEdit => 'Edit';

  @override
  String taskFlowUiInput(Object label) {
    return 'Input ($label)';
  }

  @override
  String get taskFlowUiInputHint => 'Enter text or a link';

  @override
  String get taskFlowUiProcessingSteps => 'Processing steps';

  @override
  String get taskFlowUiStart => 'Start task flow';

  @override
  String get taskFlowUiNoInput =>
      'No inputs yet. Tap below to add a web resource URL.';

  @override
  String get taskFlowUiAddResource => 'Add web resource';

  @override
  String get taskFlowUiUrlHint => 'Enter a video or audio webpage URL';

  @override
  String get taskFlowUiDeleteInput => 'Remove this input';

  @override
  String get taskFlowUiHour => 'hr';

  @override
  String get taskFlowUiMinute => 'min';

  @override
  String get taskFlowUiSecond => 'sec';

  @override
  String get taskFlowUiPreview => 'Preview: ';

  @override
  String get taskFlowUiDurationFormat => 'hh:mm:ss';

  @override
  String get taskFlowUiDurationHint =>
      'Optional: filter video resources by duration. Leave blank to show all available resources.';

  @override
  String get taskFlowUiSelectImages => 'Select images (multiple)';

  @override
  String get taskFlowUiSelectAudio => 'Select audio (multiple)';

  @override
  String get taskFlowUiSelectFiles => 'Select files (multiple)';

  @override
  String get taskFlowUiSelectVideo => 'Select videos (multiple)';

  @override
  String get taskFlowUiRemove => 'Remove';

  @override
  String taskFlowUiRemovedFileCleanupFailed(Object error) {
    return 'Could not clean up the removed file: $error';
  }

  @override
  String get taskFlowUiInitialInput => '0. Initial input';

  @override
  String taskFlowUiInputType(Object type) {
    return 'Input type: $type';
  }

  @override
  String get taskFlowUiUserFlowInput =>
      'Input provided when the user runs the task flow';

  @override
  String taskFlowUiBlockInput(Object type) {
    return 'Input: $type';
  }

  @override
  String taskFlowUiBlockOutput(Object type) {
    return 'Output: $type';
  }

  @override
  String get taskFlowUiParameters => 'Parameters:';

  @override
  String get taskFlowUiClose => 'Close';

  @override
  String get taskFlowUiSelectAppImages =>
      'Select images from the app (multiple)';

  @override
  String get taskFlowUiNoImages => 'No images';

  @override
  String get taskFlowUiSelectAppAudio => 'Select audio from the app (multiple)';

  @override
  String get taskFlowUiNoAudio => 'No audio';

  @override
  String get taskFlowUiSelectAppVideo =>
      'Select videos from the app (multiple)';

  @override
  String get taskFlowUiNoVideo => 'No videos';

  @override
  String taskFlowUiFileSelectFailed(Object error) {
    return 'Could not select the file: $error';
  }

  @override
  String taskFlowUiFileTooLarge(Object limit, Object name) {
    return '“$name” exceeds $limit MB. Choose a smaller file.';
  }

  @override
  String taskFlowUiFileUnreadable(Object name) {
    return '“$name” is empty or unreadable';
  }

  @override
  String get taskFlowUiSomeFilesMissing =>
      'Some files are missing and were skipped';

  @override
  String taskFlowUiSelectedFilesUnavailable(int count) {
    return 'Unable to access $count selected file(s). Please select all files again.';
  }

  @override
  String get taskFlowUiQueuedOne => 'Task flow added to the queue';

  @override
  String taskFlowUiQueuedMany(Object count) {
    return 'Added $count task flows to the queue';
  }

  @override
  String get taskFlowUiRunTitle => 'This Run';

  @override
  String get taskFlowUiCancelBatch => 'Cancel entire batch';

  @override
  String get taskFlowUiRestoringRecords => 'Restoring task flow records…';

  @override
  String get taskFlowUiRecordsPaused =>
      'Could not load task flow records. Task actions are paused.';

  @override
  String get taskFlowUiRecordsCleared =>
      'Records for this run have been cleared';

  @override
  String taskFlowUiRunsFinished(Object finished, Object total) {
    return '$finished of $total runs finished';
  }

  @override
  String taskFlowUiRecordsRemoved(Object count) {
    return ' · $count records cleared';
  }

  @override
  String get taskFlowUiTemporaryFiles => 'Temporary intermediate files';

  @override
  String get taskFlowUiAddBlock => 'Add block';

  @override
  String taskFlowUiInsertBlockBefore(Object index) {
    return 'Insert block before step $index';
  }

  @override
  String get taskFlowUiIncompatibleAdjacentBlocks =>
      'No block is compatible with both adjacent steps. Adjust the adjacent steps first.';

  @override
  String taskFlowUiInsertBeforeStep(Object index) {
    return 'Insert before step $index';
  }

  @override
  String get taskFlowUiUnknown => 'Unknown';

  @override
  String get taskFlowUiChooseBlock => 'Choose a block';

  @override
  String get taskFlowUiInsertBlock => 'Insert block';

  @override
  String get taskFlowUiPreviousOutput => 'Previous step output';

  @override
  String taskFlowUiNextStepNeeds(Object label) {
    return '; next step needs: $label';
  }

  @override
  String get taskFlowUiNoCompatibleBlock =>
      'No block is compatible with the current type';

  @override
  String get taskFlowUiReplaceBlock => 'Replace block';

  @override
  String get taskFlowUiBlockCompatibility =>
      'You can only replace this with a block that has compatible input and output types.';

  @override
  String get taskFlowUiTemporaryCleanupTooltip =>
      'Clean up after the next step saves its result successfully; the final step is always kept.';

  @override
  String get taskFlowUiSetParameters => 'Set parameters';

  @override
  String get taskFlowUiReplace => 'Replace';

  @override
  String get taskFlowUiViewParameters => 'Tap to view parameters';

  @override
  String get taskFlowUiTapSetParameters => 'Tap to set parameters';

  @override
  String taskFlowUiUnknownBlockType(Object name) {
    return 'Unknown block: $name';
  }

  @override
  String get taskFlowUiBlockUnregistered => 'This block type is not registered';

  @override
  String taskFlowUiStepActions(Object index) {
    return 'Actions for step $index';
  }

  @override
  String get taskFlowUiInsertBefore => 'Insert before';

  @override
  String get taskFlowUiInsertAfter => 'Insert after';

  @override
  String get taskFlowUiCopyBlock => 'Duplicate block';

  @override
  String get taskFlowUiMoveUp => 'Move up';

  @override
  String get taskFlowUiMoveUpDisabled => 'Move up (already first)';

  @override
  String get taskFlowUiMoveDown => 'Move down';

  @override
  String get taskFlowUiMoveDownDisabled => 'Move down (already last)';

  @override
  String get taskFlowUiDeleteBlock => 'Delete block';

  @override
  String taskFlowUiInputLabel(Object label) {
    return 'Input: $label';
  }

  @override
  String taskFlowUiOutputLabel(Object label) {
    return 'Output: $label';
  }

  @override
  String taskFlowUiUnregisteredBlockType(Object name) {
    return 'Block type “$name” is not registered';
  }

  @override
  String taskFlowUiBlockSettings(Object label) {
    return '$label settings';
  }

  @override
  String get taskFlowUiSendToAssistant =>
      'The user message sent to the assistant is the previous step’s output';

  @override
  String get taskFlowUiTempSpaceInfo =>
      'This step outputs to the flow’s temporary space. Its output is cleaned up after the next step saves successfully. The original save folder is preserved and restored when temporary mode is disabled.';

  @override
  String get taskFlowUiNoExtraParameters =>
      'This block has no additional parameters';

  @override
  String get taskFlowUiCancel => 'Cancel';

  @override
  String get taskFlowUiConfirm => 'Confirm';

  @override
  String get taskFlowUiConfigureModelFirst => 'Configure a model first';

  @override
  String get taskFlowUiModelUnavailable =>
      'No model is selected or the model is unavailable. Select another model.';

  @override
  String taskFlowUiModelIndexed(Object index) {
    return 'Model $index';
  }

  @override
  String get taskFlowUiUnnamedProvider => 'Unnamed provider';

  @override
  String get taskFlowUiCustomModelParameters => 'Custom model parameters';

  @override
  String get taskFlowUiTtsVoiceMissing =>
      'No TTS models have configured voices. You can enter an ID manually.';

  @override
  String get taskFlowUiVoiceUnavailable =>
      'Voice is unavailable. Select another voice.';

  @override
  String get taskFlowUiSelectVoice => 'Select a voice';

  @override
  String get taskFlowUiAssistantUnavailable => 'Assistant unavailable';

  @override
  String get taskFlowUiAssistantUseCurrent =>
      'Not specified (use the currently selected assistant)';

  @override
  String get taskFlowUiAssistantDeleted =>
      'The configured assistant was deleted. Select another assistant.';

  @override
  String get taskFlowUiChooseAssistant => 'Choose an assistant';

  @override
  String get taskFlowUiOnlyCustomAssistants =>
      'Only “My Assistants” can be selected (add one in “Chat → Assistants”)';

  @override
  String get taskFlowUiMyAssistants => 'My Assistants';

  @override
  String get taskFlowUiNoCustomAssistants =>
      'No custom assistants yet. Create one in “Chat → Assistants”.';

  @override
  String get taskFlowUiYes => 'Yes';

  @override
  String get taskFlowUiNo => 'No';

  @override
  String get taskFlowUiDefaultRoot => 'Default (root folder)';

  @override
  String get taskFlowUiSelect => 'Select';

  @override
  String get taskFlowUiSelectSaveFolder => 'Choose a save folder';

  @override
  String get taskFlowUiCatCatchVideo => 'Video';

  @override
  String get taskFlowUiCatCatchAudio => 'Audio';

  @override
  String get taskFlowUiCatCatchEither =>
      'Video or audio (filter based on downstream steps)';

  @override
  String get taskFlowUiManual => 'Manual';

  @override
  String get taskFlowUiAutomatic => 'Automatic';

  @override
  String get taskFlowUiAutomaticPrompt => 'Automatic with confirmation';

  @override
  String get taskFlowUiEditTitle => 'Edit Task Flow';

  @override
  String get taskFlowUiCreateTitle => 'New Task Flow';

  @override
  String taskFlowUiStepNumber(Object index, Object message) {
    return 'Step $index: $message';
  }

  @override
  String taskFlowUiInputTypeValue(Object type) {
    return 'Input type: $type';
  }

  @override
  String taskFlowUiBlockInputValue(Object type) {
    return 'Input: $type';
  }

  @override
  String taskFlowUiBlockOutputValue(Object type) {
    return 'Output: $type';
  }

  @override
  String taskFlowUiCleanupError(Object error) {
    return 'Could not clean up the removed file: $error';
  }

  @override
  String taskFlowUiSelectFileError(Object error) {
    return 'Could not select the file: $error';
  }

  @override
  String taskFlowUiLargeFile(Object limit, Object name) {
    return '“$name” exceeds $limit MB. Choose a smaller file.';
  }

  @override
  String taskFlowUiUnreadableFile(Object name) {
    return '“$name” is empty or unreadable';
  }

  @override
  String get taskFlowUiTemporary => 'Temporary';

  @override
  String get taskFlowUiTemporaryFileHint =>
      'Temporary file (cleaned up after the next step succeeds)';

  @override
  String taskFlowUiUnregisteredBlock(Object name) {
    return 'Block type “$name” is not registered';
  }

  @override
  String taskFlowUiRunSummary(Object finished, Object total) {
    return '$finished of $total runs finished';
  }

  @override
  String taskFlowUiClearedRecordCount(Object count) {
    return ' · $count records cleared';
  }

  @override
  String taskFlowUiInputOutput(Object input, Object output) {
    return 'Input: $input → Output: $output';
  }

  @override
  String get unifiedTaskDownloadTag => 'Download';

  @override
  String get unifiedTaskGroupTag => 'Group';

  @override
  String get unifiedTaskSynthesisTag => 'Synthesis';

  @override
  String get unifiedTaskWaitingConfirmation => 'Awaiting confirmation';

  @override
  String get unifiedTaskUnread => 'Unread';

  @override
  String get taskFlowCardTag => 'Task Flow';

  @override
  String get taskFlowCardQueued => 'Queued (waiting for resources)';

  @override
  String taskFlowCardCompletedProgress(Object done, Object total) {
    return '$done of $total completed';
  }

  @override
  String taskFlowCardCountLabel(Object count, Object label) {
    return '$count $label';
  }

  @override
  String get taskFlowCardFailedLabel => 'failed';

  @override
  String get taskFlowCardSkippedLabel => 'skipped';

  @override
  String get taskFlowCardCancelledLabel => 'cancelled';

  @override
  String get taskFlowCardInterruptedLabel => 'interrupted';

  @override
  String get taskFlowCardCancelFlow => 'Cancel flow';

  @override
  String get taskFlowCardRetry => 'Retry';

  @override
  String get taskFlowCardCancelBatch => 'Cancel entire batch';

  @override
  String get taskFlowCardDelete => 'Delete';

  @override
  String get taskFlowCardRetryFlow => 'Retry task flow';

  @override
  String get taskFlowCardNoSnapshot =>
      'This run has no snapshot. It will start over using the current flow configuration.';

  @override
  String get taskFlowCardRetryInfo =>
      'Starting over downloads files and calls models again. Retry with the configuration used at launch, or explicitly choose the latest configuration. To reuse completed steps, choose “Continue this execution.”';

  @override
  String get taskFlowCardRunLatest => 'Run with latest configuration';

  @override
  String get taskFlowCardRetryOriginal => 'Retry with original configuration';

  @override
  String get taskFlowCardContinueExecution => 'Continue this execution';

  @override
  String get taskFlowCardRetryAsNew => 'Run again';

  @override
  String get taskFlowCheckpointTitle => 'Files and saved results';

  @override
  String taskFlowCheckpointLastSuccess(String step) {
    return 'Step result: $step';
  }

  @override
  String get taskFlowCheckpointInitialInput => 'Starting input';

  @override
  String get taskFlowCheckpointOutput => 'saved output';

  @override
  String taskFlowCheckpointMappedStep(String step) {
    return 'Item outcomes for $step';
  }

  @override
  String taskFlowCheckpointItem(int index, String source) {
    return 'Item $index · $source';
  }

  @override
  String taskFlowCheckpointUnavailable(String type) {
    return '$type · unavailable';
  }

  @override
  String taskFlowCheckpointMissingFile(String name) {
    return 'Saved file “$name” is unavailable. You can retry as a new execution.';
  }

  @override
  String get taskFlowCheckpointUnknownFile => 'file';

  @override
  String get taskFlowDetails => 'Details';

  @override
  String get taskFlowDetailsUnavailable =>
      'This task record is no longer available.';

  @override
  String get taskFlowDetailsProgress => 'Steps and item results';

  @override
  String get taskFlowDetailsFiles => 'Inputs and saved files';

  @override
  String get taskFlowTechnicalDetails => 'Technical details';

  @override
  String taskFlowTechnicalIds(String executionId, String flowId) {
    return 'Execution ID: $executionId\nFlow ID: $flowId';
  }

  @override
  String taskFlowTechnicalStatus(String status) {
    return 'Status: $status';
  }

  @override
  String get taskFlowDetailsCopied => 'Safe details copied';

  @override
  String get taskFlowDetailsCopySafe => 'Copy safe details';

  @override
  String get taskFlowCardDeleteRecord => 'Delete task flow record';

  @override
  String get taskFlowCardDeleteBatchConfirm =>
      'Deleting this run will cancel unfinished tasks in the batch and clear their subtask records. Delete?';

  @override
  String get taskFlowCardDeleteRunningConfirm =>
      'This flow is running. Deleting it will cancel its active tasks. Delete?';

  @override
  String get taskFlowCardDeleteRecordConfirm =>
      'Delete this flow record and its subtask records?';

  @override
  String get taskFlowCardDeleteConfirm => 'Delete this flow record?';

  @override
  String get taskFlowCardSaveCancelStateError =>
      'Could not save the flow cancellation state. Try deleting again.';

  @override
  String get taskFlowCardStillRunning =>
      'The flow is still running after cancellation.';

  @override
  String get taskFlowCardSaveDeleteStateError =>
      'Could not save the flow record deletion state. Try deleting again.';

  @override
  String get taskFlowCardConfirm => 'Confirm';

  @override
  String get taskFlowCardWaiting => 'Waiting';

  @override
  String get taskFlowCardRunning => 'Running';

  @override
  String get taskFlowCardPaused => 'Paused';

  @override
  String get taskFlowCardCompleted => 'Completed';

  @override
  String get taskFlowCardFailed => 'Failed';

  @override
  String get taskFlowCardCanceled => 'Canceled';

  @override
  String get taskFlowCardInterrupted => 'Interrupted';

  @override
  String get taskFlowCardSucceeded => 'Skipped';

  @override
  String get taskFlowCardPause => 'Pause flow';

  @override
  String get taskFlowCardResume => 'Resume flow';

  @override
  String get taskFlowCardResumeInterrupted => 'Resume from interrupted step';

  @override
  String get taskFlowCardCancel => 'Cancel';

  @override
  String get unifiedTaskType => 'Task type';

  @override
  String get unifiedTaskCreatedAt => 'Created';

  @override
  String get unifiedTaskCompletedAt => 'Completed';

  @override
  String get unifiedTaskResultStatus => 'Result status';

  @override
  String get unifiedTaskPartialResult =>
      'Partial result; content may be incomplete';

  @override
  String get unifiedTaskErrorDetails => 'Error details';

  @override
  String get unifiedTaskViewErrorDetails => 'View error details';

  @override
  String get unifiedTaskOcrPerImage => 'Recognize each image';

  @override
  String unifiedTaskOcrPageIndex(Object index) {
    return 'Image $index';
  }

  @override
  String get unifiedTaskOcrPending => 'Waiting to recognize';

  @override
  String get unifiedTaskOcrRunning => 'Recognizing';

  @override
  String get unifiedTaskCompleted => 'Completed';

  @override
  String get unifiedTaskIncomplete => 'Incomplete result';

  @override
  String get unifiedTaskOcrFailed => 'Recognition failed';

  @override
  String get unifiedTaskCancelled => 'Canceled';

  @override
  String get unifiedTaskWaitingStart => 'Waiting to start...';

  @override
  String get unifiedTaskSteps => 'Steps';

  @override
  String get unifiedTaskStartNow => 'Start now';

  @override
  String get unifiedTaskOpenFile => 'Open file';

  @override
  String get unifiedTaskRetrySave => 'Retry saving only';

  @override
  String get unifiedTaskRetryPartialSave => 'Retry saving partial result only';

  @override
  String get unifiedTaskSavePartialResult => 'Save partial result';

  @override
  String get unifiedTaskRetry => 'Retry';

  @override
  String get unifiedTaskCancel => 'Cancel';

  @override
  String get unifiedTaskDelete => 'Delete';

  @override
  String get unifiedTaskFormatUnsupported =>
      'Preview is not supported for this format';

  @override
  String unifiedTaskLoadFailed(Object error) {
    return 'Load failed: $error';
  }

  @override
  String unifiedTaskPlaybackFailed(Object error) {
    return 'Playback failed: $error';
  }

  @override
  String get unifiedTaskAudioFile => 'Audio file';

  @override
  String get unifiedTaskPreviewLoadFailed => 'Could not load preview';

  @override
  String get unifiedTaskUnknownSize => 'Unknown size';

  @override
  String get unifiedTaskUnnamedRecording => 'Untitled recording';

  @override
  String get unifiedTaskPause => 'Pause';

  @override
  String get unifiedTaskClearTask => 'Clear task';

  @override
  String get unifiedTaskContinue => 'Continue';

  @override
  String get unifiedTaskRemoveFromList => 'Remove from list';

  @override
  String get unifiedTaskSynthesisText => 'Synthesized text';

  @override
  String get unifiedTaskViewFullSynthesisText => 'View full synthesized text';

  @override
  String get unifiedTaskStatus => 'Status';

  @override
  String get unifiedTaskDetails => 'Details';

  @override
  String get unifiedTaskSynthesisError => 'Synthesis error details';

  @override
  String get unifiedTaskClose => 'Close';

  @override
  String get unifiedTaskRawRequestResponse => 'Raw request and response';

  @override
  String get unifiedTaskRawRequestBody => 'Raw request body:';

  @override
  String get unifiedTaskRawResponseBody => 'Raw response body:';

  @override
  String get commonJustNow => 'Just now';

  @override
  String commonMinutesAgo(Object count) {
    return '$count min ago';
  }

  @override
  String commonHoursAgo(Object count) {
    return '$count hr ago';
  }

  @override
  String unifiedDurationSeconds(Object seconds) {
    return '$seconds sec';
  }

  @override
  String unifiedDurationMinutesSeconds(Object minutes, Object seconds) {
    return '$minutes min $seconds sec';
  }

  @override
  String unifiedDurationHoursMinutes(Object hours, Object minutes) {
    return '$hours hr $minutes min';
  }

  @override
  String get unifiedTaskTypeOcr => 'Image text recognition';

  @override
  String get unifiedTaskTypeAsr => 'Audio transcription';

  @override
  String get unifiedTaskTypeAudioSeparation => 'Audio separation';

  @override
  String backgroundTaskGeneratedOcrTitle(Object basename) {
    return 'OCR: $basename';
  }

  @override
  String backgroundTaskGeneratedAudioSeparationTitle(Object basename) {
    return 'Audio separation: $basename';
  }

  @override
  String get unifiedTaskTypeChat => 'Assistant chat';

  @override
  String get unifiedTaskPlayAudio => 'Play audio';

  @override
  String get unifiedTaskPauseAudio => 'Pause audio';

  @override
  String get catcatchFlowActionNotStarted =>
      'Flow action did not start. Check the flow status and try again.';

  @override
  String catcatchFlowActionFailed(Object error) {
    return 'Flow action failed: $error';
  }

  @override
  String get catcatchWebViewRecoveryGuidance =>
      'Automatic page scanning timed out. Sign in or configure a user script on this page; after media is detected, choose Continue flow.';

  @override
  String get browserRecoveryContinue => 'Continue flow';

  @override
  String get catcatchSkipped => 'Skipped (nothing to process)';

  @override
  String catCatchDetailMediaResources(Object count) {
    return 'Found $count media resources';
  }

  @override
  String catCatchDetailResources(Object count) {
    return 'Found $count resources';
  }

  @override
  String catCatchDetailBrowserResources(Object count) {
    return 'Browser found $count resources';
  }

  @override
  String catCatchDetailPlaylistResources(Object total, Object segments) {
    return 'Found $total resources ($segments playlist segments)';
  }

  @override
  String catCatchDetailChooseResource(Object count) {
    return '$count resources found. Choose one.';
  }

  @override
  String get catCatchDetailAutoSelectFirst =>
      'Automatically selected result 1 and started downloading';

  @override
  String get catCatchDetailAutoSelectRemaining =>
      '1 result remains; started downloading automatically';

  @override
  String catCatchDetailSkipFormat(Object extension) {
    return 'Conversion skipped for .$extension; this format needs no conversion';
  }

  @override
  String get catCatchDetailSkipNoExtension =>
      'Conversion skipped; this format needs no conversion';

  @override
  String catCatchDetailDurationFiltered(
    Object duration,
    Object remaining,
    Object removed,
  ) {
    return 'After filtering for $duration, $remaining results remain ($removed unmatched resources excluded)';
  }

  @override
  String catCatchDetailDurationAllMatch(Object count, Object duration) {
    return 'All $count resources match the $duration duration filter';
  }

  @override
  String catCatchDurationHours(Object count) {
    return '${count}h';
  }

  @override
  String catCatchDurationMinutes(Object count) {
    return '${count}m';
  }

  @override
  String catCatchDurationSeconds(Object count) {
    return '${count}s';
  }

  @override
  String get catcatchRetryStep => 'Retry this step';

  @override
  String catcatchCollapseSegments(Object count) {
    return 'Hide $count segments';
  }

  @override
  String catcatchShowSegments(Object count) {
    return 'Show $count segments';
  }

  @override
  String catcatchSelectedResources(Object selected, Object total) {
    return '$selected of $total resources selected';
  }

  @override
  String catcatchDetectedMediaResources(Object count) {
    return '$count media resources detected';
  }

  @override
  String get catcatchFlowSelectOrCombine =>
      '(select one resource or combine an audio/video pair)';

  @override
  String get catcatchSelectMultiple => '(tap to select; multiple allowed)';

  @override
  String get catcatchWaitingForResources => 'Waiting for flow resources';

  @override
  String catcatchDownloadSelected(Object count) {
    return 'Download $count selected resources';
  }

  @override
  String get catcatchSelectResources => 'Select resources';

  @override
  String get catcatchPossibleSplit =>
      '⚠ Possible separate audio and video streams';

  @override
  String get catcatchSplitExplanation =>
      'These resources may be separate audio and video streams for the same video. You can combine them or download only one stream.';

  @override
  String get catcatchAudioStream => '🎵 Audio stream';

  @override
  String get catcatchVideoStream => '🎬 Video stream';

  @override
  String get catcatchMergeAudioVideo => 'Combine audio and video';

  @override
  String get catcatchVideoOnly => 'Video only';

  @override
  String get catcatchAudioOnly => 'Audio only';

  @override
  String get catcatchSegmentsPlaylistPreview =>
      'Preview segments using the playlist';

  @override
  String get catcatchPreviewAudio => 'Preview audio';

  @override
  String get catcatchPreviewVideo => 'Preview video';

  @override
  String catcatchDuration(Object duration) {
    return 'Duration: $duration';
  }

  @override
  String get catcatchSegment => 'Segment';

  @override
  String get catcatchPlaylist => 'Playlist';

  @override
  String get catcatchFullVideo => 'Full video';

  @override
  String get catcatchSeparateTracks => 'Separate tracks';

  @override
  String get catcatchPreviewPlaylistOnly => 'Preview using the playlist';

  @override
  String get catcatchPreviewUnsupported => 'Preview is not supported';

  @override
  String get catcatchUnknownFormat => 'Unknown format';

  @override
  String get catcatchNeedPlaylistProcessing => 'Playlist processing required';

  @override
  String get catcatchSpecialFormatDetected => 'Special format detected';

  @override
  String catcatchPlaylistInfo(Object format) {
    return 'This resource is a playlist ($format). It must be parsed and all segments downloaded and combined into a playable video.';
  }

  @override
  String catcatchFormatInfo(Object format) {
    return 'The downloaded file is in $format, not standard MP4. The built-in pure Dart remux engine will convert it to MP4 (TS/FLV/EV1 require no external dependencies).';
  }

  @override
  String get catcatchContinueBeforeConfirm =>
      'Resume the flow before confirming format handling';

  @override
  String get catcatchAutoProcess => 'Process automatically';

  @override
  String get catcatchKeepOriginalFormat => 'Keep original format';

  @override
  String get catcatchResumeSupported => 'Resume supported';

  @override
  String get catcatchResumeUnsupported => 'This site does not support resuming';

  @override
  String get catcatchPauseDownload => 'Pause download';

  @override
  String get catcatchResumeDownload => 'Resume download';

  @override
  String get catcatchRestartDownload => 'Download again';

  @override
  String get catcatchPendingFormatAction => 'Waiting for flow resources';

  @override
  String get quitDialogTitle => 'Quit app?';

  @override
  String quitDialogRunningTasks(Object count) {
    return '$count tasks are running. Quitting will interrupt them. Do you want to quit?';
  }

  @override
  String get quitDialogNoTasks => 'Do you want to quit Stroom?';

  @override
  String get quitDialogCancel => 'Cancel';

  @override
  String get quitDialogExit => 'Quit';

  @override
  String get searchPanelNewConversation => 'New conversation';

  @override
  String get searchPanelTitle => 'Search conversations';

  @override
  String get searchPanelHint => 'Enter a keyword...';

  @override
  String get searchPanelByTitle => 'Search titles';

  @override
  String get searchPanelByContent => 'Search content';

  @override
  String searchPanelResults(Object count) {
    return '$count results';
  }

  @override
  String get searchPanelPrompt => 'Enter a keyword to search';

  @override
  String get searchPanelNoResults => 'No matching conversations found';

  @override
  String get topicItemNew => 'New topic';

  @override
  String get topicItemUnpin => 'Unpin';

  @override
  String get topicItemPin => 'Pin';

  @override
  String get topicItemMarkUnread => 'Mark as unread';

  @override
  String get topicItemMarkRead => 'Mark as read';

  @override
  String get topicItemRename => 'Rename';

  @override
  String get topicItemAutoName => 'Auto name';

  @override
  String get topicItemDelete => 'Delete';

  @override
  String get galleryChoiceTitle => 'Choose an image source';

  @override
  String get galleryChoiceDevice => 'Device gallery';

  @override
  String get galleryChoiceDeviceDescription =>
      'Browse photos and videos on your device';

  @override
  String get galleryChoiceApp => 'App gallery';

  @override
  String get galleryChoiceAppDescription => 'Choose from the app gallery';

  @override
  String get appMediaUnreadable => 'Could not read file';

  @override
  String appMediaLoadError(Object error) {
    return 'Could not load files: $error';
  }

  @override
  String appMediaClearSelection(Object count) {
    return 'Clear ($count)';
  }

  @override
  String appMediaConfirmSelectionCount(Object count) {
    return 'Done ($count)';
  }

  @override
  String get appMediaConfirmSelection => 'Done';

  @override
  String get appMediaEmptyFolder => 'This folder is empty';

  @override
  String get appMediaRoot => 'Go to root folder';

  @override
  String appMediaParentFolder(Object name) {
    return 'Back: $name';
  }

  @override
  String appMediaSelectedFiles(Object count) {
    return '$count files selected';
  }

  @override
  String get chatAlbumPickerTitle => 'App album';

  @override
  String get chatAlbumPickerEmpty => 'No images available';

  @override
  String appAlbumPickerSelectedImages(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count images selected',
      one: '$count image selected',
    );
    return '$_temp0';
  }

  @override
  String get chatFilePickerTitle => 'Choose files';

  @override
  String get chatFilePickerTabText => 'Text';

  @override
  String get chatFilePickerTabImages => 'Images';

  @override
  String get chatFilePickerTabVideos => 'Videos';

  @override
  String get chatFilePickerTabAudio => 'Audio';

  @override
  String get chatFilePickerEmpty => 'No files available';

  @override
  String get chatFilePickerLoadFailed => 'Could not load files';

  @override
  String get chatVideoPickerTitle => 'Choose app videos';

  @override
  String get chatVideoPickerEmpty => 'No videos available';

  @override
  String get imagePreviewCrop => 'Crop';

  @override
  String get imagePreviewEdit => 'Edit';

  @override
  String get imagePreviewLoadFailed => 'Could not load image';

  @override
  String runningElapsed(Object elapsed) {
    return 'Running for $elapsed';
  }

  @override
  String get chatAttachmentFile => 'Attach file';

  @override
  String get chatAttachmentCamera => 'Take photo';

  @override
  String get chatAttachmentDeviceGallery => 'Device gallery';

  @override
  String get chatAttachmentDeviceFiles => 'Device files';

  @override
  String get chatAttachmentAppFiles => 'App files';

  @override
  String fileManagerTodayTime(Object time) {
    return 'Today $time';
  }

  @override
  String fileManagerYesterdayTime(Object time) {
    return 'Yesterday $time';
  }

  @override
  String fileManagerDaysAgoTime(Object days, Object time) {
    return '$days days ago $time';
  }

  @override
  String get markdownGenerating => 'Generating...';

  @override
  String get htmlPreview => 'Preview';

  @override
  String get htmlReturnToCard => 'Return to card';

  @override
  String get htmlGenerating => 'Generating...';

  @override
  String get htmlFullscreen => 'View fullscreen';

  @override
  String get htmlViewCode => 'View code';

  @override
  String get codeScrollToBottom => 'Scroll to bottom';

  @override
  String get codeSave => 'Save';

  @override
  String get codeDisableWrap => 'Disable wrapping';

  @override
  String get codeEnableWrap => 'Wrap lines';

  @override
  String codeCopyFailed(Object error) {
    return 'Copy failed: $error';
  }

  @override
  String get codeCopied => 'Copied';

  @override
  String get codeCopy => 'Copy';

  @override
  String get codeEmptySave => 'Code is empty and cannot be saved';

  @override
  String get codeSaveTitle => 'Save code';

  @override
  String codeSavedTo(Object path) {
    return 'Saved to: $path';
  }

  @override
  String codeSaveFailed(Object error) {
    return 'Save failed: $error';
  }

  @override
  String get fileManagerCopy => 'Copy';

  @override
  String get fileManagerMove => 'Move';

  @override
  String get fileManagerRename => 'Rename';

  @override
  String get fileManagerExport => 'Export';

  @override
  String get fileManagerDelete => 'Delete';

  @override
  String get fileManagerAncestorFolders => 'Ancestor folders';

  @override
  String get fileManagerRoot => 'Root';

  @override
  String fileManagerSelectedItems(Object count) {
    return '$count selected';
  }

  @override
  String get fileManagerSelectAll => 'Select all';

  @override
  String get fileManagerRenameUndo => 'Last batch rename result and undo';

  @override
  String fileManagerSortBy(Object field) {
    return 'Sort ($field)';
  }

  @override
  String get fileManagerSortCreated => 'Sort by created date';

  @override
  String get fileManagerSortModified => 'Sort by modified date';

  @override
  String get fileManagerSortName => 'Sort by name';

  @override
  String get fileManagerSortSize => 'Sort by size';

  @override
  String get fileManagerListView => 'List view';

  @override
  String get fileManagerThumbnailView => 'Thumbnail view';

  @override
  String get fileManagerCreateFolder => 'Create folder';

  @override
  String get fileManagerRefresh => 'Refresh list';

  @override
  String get fileManagerEmptyFolder => 'This folder is empty';

  @override
  String get fileManagerNoFiles => 'No files';

  @override
  String get fileManagerBackRoot => 'Back to root';

  @override
  String fileManagerBackFolder(Object name) {
    return 'Back: $name';
  }

  @override
  String get fileManagerMultiSelect => 'Select multiple';

  @override
  String get fileManagerOpen => 'Open';

  @override
  String get fileManagerPreview => 'Preview';

  @override
  String fileManagerFolderAndFilesCount(Object files, Object folders) {
    return '$files files, $folders subfolders';
  }

  @override
  String fileManagerSubfoldersCount(Object count) {
    return '$count subfolders';
  }

  @override
  String fileManagerFilesCount(Object count) {
    return '$count files';
  }

  @override
  String get fileManagerEmptyFolderLabel => 'Empty folder';

  @override
  String fileManagerFileExists(Object format, Object name) {
    return 'File “$name.$format” already exists';
  }

  @override
  String fileManagerRenameFailed(Object error) {
    return 'Rename failed: $error';
  }

  @override
  String get fileManagerChooseTargetFolder => 'Choose a destination folder';

  @override
  String get fileManagerAlreadyAtDestination =>
      'The file is already at the destination';

  @override
  String get fileManagerMoveNameConflict =>
      'A file with the same name already exists in the destination. Move canceled.';

  @override
  String fileManagerMoveFailed(Object error) {
    return 'Move failed: $error';
  }

  @override
  String get fileManagerChooseCopyDestination => 'Choose a folder to copy to';

  @override
  String fileManagerCopyFailed(Object error) {
    return 'Copy failed: $error';
  }

  @override
  String get fileManagerDeleteConfirmTitle => 'Confirm deletion';

  @override
  String get fileManagerDeleteFileConfirm =>
      'Delete this file? This action cannot be undone.';

  @override
  String get fileManagerCancel => 'Cancel';

  @override
  String fileManagerDeleteFailed(Object error) {
    return 'Delete failed: $error';
  }

  @override
  String get fileManagerFolderAlreadyThere =>
      'The folder is already at the destination. Operation canceled.';

  @override
  String get fileManagerFolderConflict =>
      'A folder with the same name exists at the destination, or the destination is inside the selected folder. Operation canceled.';

  @override
  String get fileManagerBatchDeleteTitle => 'Confirm bulk deletion';

  @override
  String fileManagerDeleteSelectedConfirm(Object count) {
    return 'Delete the $count selected items? This action cannot be undone.';
  }

  @override
  String fileManagerBatchDeleteFailed(Object error) {
    return 'Bulk delete failed: $error';
  }

  @override
  String get fileManagerExportConflict =>
      'Export paths for the selected files and folders conflict';

  @override
  String get fileManagerSelectedAlreadyThere =>
      'The selected file is already at the destination. Move canceled.';

  @override
  String fileManagerBatchMoveFailed(Object error) {
    return 'Bulk move failed: $error';
  }

  @override
  String get fileManagerCopyConflict =>
      'The selection contains files with duplicate names. Copy canceled; copy them one at a time.';

  @override
  String fileManagerBatchCopyFailed(Object error) {
    return 'Bulk copy failed: $error';
  }

  @override
  String get fileManagerClosedError => 'The file page is closed';

  @override
  String fileManagerBatchRenameFailed(Object error) {
    return 'Bulk rename failed: $error';
  }

  @override
  String get fileManagerFolderNameHint => 'Enter a folder name';

  @override
  String get fileManagerCreate => 'Create';

  @override
  String get fileManagerFolderExists => 'Folder already exists';

  @override
  String fileManagerCreateFolderFailed(Object error) {
    return 'Could not create folder: $error';
  }

  @override
  String fileManagerFolderCreated(Object name) {
    return 'Folder “$name” created';
  }

  @override
  String get fileManagerRenameFolderTitle => 'Rename folder';

  @override
  String get fileManagerNewNameHint => 'Enter a new name';

  @override
  String get fileManagerTargetFolderConflict =>
      'A folder with the same name already exists at the destination. Operation canceled.';

  @override
  String get fileManagerMoveFolderTitle => 'Move folder to…';

  @override
  String get fileManagerCopyFolderTitle => 'Copy folder to…';

  @override
  String get fileManagerFolderSelfConflict =>
      'A folder with the same name exists at the destination, or the destination is the folder itself. Operation canceled.';

  @override
  String fileManagerDeleteFolderConfirm(Object count, Object name) {
    return 'Delete folder “$name”? Its $count files will also be deleted.';
  }

  @override
  String fileManagerDeleteEmptyFolderConfirm(Object name) {
    return 'Delete empty folder “$name”?';
  }

  @override
  String get fileManagerDeleteFolderTitle => 'Confirm folder deletion';

  @override
  String fileManagerRefreshFailed(Object error) {
    return 'Refresh failed: $error';
  }

  @override
  String get fileManagerRefreshed => 'File list refreshed';

  @override
  String get fileManagerRenameFileTitle => 'Rename file';

  @override
  String get fileManagerFormat => 'Format';

  @override
  String get fileManagerFolderAtDestination =>
      'Folder is already at the destination';

  @override
  String get folderPickerTitle => 'Choose folder';

  @override
  String get folderPickerExists => 'Folder already exists';

  @override
  String folderPickerCreateFailed(Object error) {
    return 'Could not create folder: $error';
  }

  @override
  String folderPickerRefreshFailed(Object error) {
    return 'Could not refresh folder list: $error';
  }

  @override
  String get folderPickerInstruction =>
      'Click to select; double-click to open a folder';

  @override
  String get folderPickerFileName => 'File name';

  @override
  String get folderPickerFileNameHint => 'Enter a file name';

  @override
  String get folderPickerBack => 'Go up one level';

  @override
  String folderPickerPath(Object path) {
    return 'Root > $path';
  }

  @override
  String get folderPickerRoot => 'Root';

  @override
  String get folderPickerCurrentFolder => 'Current folder';

  @override
  String get folderPickerSubfolders => 'Subfolders';

  @override
  String get folderPickerNoFolders => 'No folders';

  @override
  String get folderPickerExistingFolders => 'Existing folders';

  @override
  String get folderPickerCreateNew => 'Create new folder';

  @override
  String get folderPickerFolderNameHint => 'Enter a folder name';

  @override
  String get folderPickerCancelCreate => 'Cancel creation';

  @override
  String get folderPickerCancel => 'Cancel';

  @override
  String get folderPickerConfirm => 'Done';

  @override
  String batchRunReadFailed(Object error) {
    return 'Could not read file list: $error';
  }

  @override
  String get batchRunPreparing => 'Preparing…';

  @override
  String get batchRunUndo => 'Undo';

  @override
  String get batchRunRename => 'Rename';

  @override
  String batchRunFailedAction(Object label) {
    return 'Could not $label';
  }

  @override
  String batchRunCompletedCount(Object count, Object label) {
    return '$label $count items';
  }

  @override
  String batchRunSummary(
    Object completed,
    Object failed,
    Object label,
    Object remaining,
  ) {
    return '$label: $completed succeeded, $failed failed, $remaining remaining';
  }

  @override
  String batchRunFailedItem(Object id, Object name) {
    return 'Failed: $id → $name';
  }

  @override
  String get batchRunReportCopied => 'Execution report copied';

  @override
  String get batchRunCopyFailed => 'Copy failed. Try again.';

  @override
  String batchRunWorking(Object label) {
    return '$label…';
  }

  @override
  String get batchRunTitle => 'Batch rename results';

  @override
  String get batchRunStoppedRetain =>
      'Stopping keeps completed items. You can undo them on the results page.';

  @override
  String get batchRunFailedRemaining =>
      'Failed; remaining items were not processed';

  @override
  String get batchRunUndoInfo =>
      'Undo restores the original names for items completed in this run. Undo is refused if the file list has changed since.';

  @override
  String get batchRunUncertain =>
      'Some item states could not be confirmed. Check the file list; automatic undo is unavailable to avoid overwriting files.';

  @override
  String get batchRunUndoing => 'Restoring original names…';

  @override
  String get batchRunStopping => 'Stopping…';

  @override
  String get batchRunStopRemaining => 'Stop remaining items';

  @override
  String get batchRunCopyReport => 'Copy report';

  @override
  String batchRunUndoRemaining(Object count) {
    return 'Continue undoing the remaining $count';
  }

  @override
  String get batchRunUndoCompleted => 'Undo completed renames';

  @override
  String get batchRunDone => 'Done';

  @override
  String get codeEditorTitle => 'Edit parameter value';

  @override
  String get codeEditorFormat => 'Format';

  @override
  String get codeEditorCancel => 'Cancel';

  @override
  String get codeEditorConfirm => 'OK';

  @override
  String get codeEditorInvalidJson => 'Invalid JSON. Fix it before saving.';

  @override
  String get codeEditorParamPath =>
      'Parameter name path (expanded into nested JSON when sent)';

  @override
  String codeEditorErrorPosition(String line, String column, String message) {
    return 'Line $line, column $column: $message';
  }

  @override
  String codeEditorJsonError(String message) {
    return 'JSON format error: $message';
  }

  @override
  String get codeEditorInvalidFormat => 'Invalid JSON format';

  @override
  String get toolCallCompacted => 'Compacted';

  @override
  String get mermaidSaveEmpty => 'Mermaid code is empty. Nothing to save.';

  @override
  String mermaidFolderLoadFailed(String error) {
    return 'Could not load folders: $error';
  }

  @override
  String get mermaidSaveTitle => 'Save Mermaid diagram';

  @override
  String get mermaidSaveHint => 'Choose or create a folder for the .mmd file';

  @override
  String get mermaidSaveFilenameHint =>
      'Enter a file name (.mmd is added automatically)';

  @override
  String get mermaidFilenameEmpty => 'File name cannot be empty';

  @override
  String mermaidSaveSuccess(String folder, String name) {
    return 'Saved to text storage: $folder/$name.mmd';
  }

  @override
  String mermaidSaveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String get mermaidPrepareEngine => 'Preparing rendering engine...';

  @override
  String get mermaidRetry => 'Retry';

  @override
  String get batchRuleEmpty => 'Cannot be empty';

  @override
  String get batchRuleNumber => 'Enter a number';

  @override
  String get batchRulePositive => 'Enter a number greater than 0';

  @override
  String batchRuleMin(String min) {
    return 'Must be at least $min';
  }

  @override
  String batchRuleMax(String max) {
    return 'Must be no greater than $max';
  }

  @override
  String get batchRulePrefix => 'Prefix';

  @override
  String get batchRuleSuffix => 'Suffix';

  @override
  String get batchRuleStart => 'Start';

  @override
  String get batchRuleStep => 'Step';

  @override
  String get batchRuleDigits => 'Digits';

  @override
  String get batchRuleSeparator => 'Separator';

  @override
  String get batchRuleRestartFolder => 'Restart numbering in each folder';

  @override
  String get batchRuleNumberHelp =>
      'Numbers follow preview order; excluded items do not use a number. Step can be negative or 0.';

  @override
  String get batchRuleFind => 'Find';

  @override
  String get batchRuleReplace => 'Replace with (leave empty to delete)';

  @override
  String get batchRuleCaseSensitive => 'Case sensitive';

  @override
  String get batchRuleRegex => 'Regular expression';

  @override
  String get batchRuleFirstOnly => 'Replace first match only';

  @override
  String get batchRuleRegexHelp =>
      'Capture groups: \$1, \$2; full match: \$0; literal \$: \$\$. Example: ^IMG_(\\d+)\$ → Photo_\$1';

  @override
  String get batchRuleFindRequired => 'Enter text to find to enable this rule.';

  @override
  String get batchRuleBeginning => 'Beginning';

  @override
  String get batchRuleEnd => 'End';

  @override
  String get batchRulePosition => 'Position';

  @override
  String get batchRuleInsertText => 'Text to insert';

  @override
  String get batchRuleBeforeChar => 'Before character N';

  @override
  String get batchRulePositionHelp =>
      'Positions start at 1; values beyond the end are appended. Combined emoji count as one character.';

  @override
  String get batchRuleFromBeginning => 'From beginning';

  @override
  String get batchRuleFromEnd => 'From end';

  @override
  String get batchRuleFromChar => 'Starting at character N';

  @override
  String get batchRuleCount => 'Count';

  @override
  String get batchRuleDeleteHelp =>
      'If deletion empties the name, a later insert rule must add text before execution.';

  @override
  String get batchRuleUpper => 'UPPERCASE';

  @override
  String get batchRuleLower => 'lowercase';

  @override
  String get batchRuleFirstUpper => 'Capitalize first letter';

  @override
  String get batchRuleTitleCase => 'Capitalize Each Word';

  @override
  String get batchRuleTemplate => 'New name template';

  @override
  String batchRuleTemplateHint(String n, String name) {
    return 'Course_${n}_$name';
  }

  @override
  String batchRuleTemplateHelp(
    String name,
    String n,
    String folder,
    String created,
    String modified,
    String ext,
  ) {
    return '$name original name · $n sequence · $folder folder name\n$created creation date · $modified modified date · $ext original extension\nDate format YYYY-MM-DD; missing dates are reported. The template replaces the whole base name; the extension is kept automatically.';
  }

  @override
  String get batchRuleTrim => 'Trim leading and trailing spaces';

  @override
  String get batchRuleCollapseSpaces =>
      'Replace consecutive spaces with one space';

  @override
  String get batchRuleActions => 'Rule actions';

  @override
  String get batchRuleDuplicate => 'Duplicate rule';

  @override
  String get batchRuleRemove => 'Delete rule';

  @override
  String get batchRuleMoveUp => 'Move rule up';

  @override
  String get batchRuleMoveDown => 'Move rule down';

  @override
  String get batchDlgSavePreset => 'Save preset';

  @override
  String get batchDlgPresetName => 'Preset name';

  @override
  String get batchDlgPresetHint =>
      'Saves rules and order, but not exclusions or manual names';

  @override
  String get batchDlgCancel => 'Cancel';

  @override
  String get batchDlgSave => 'Save';

  @override
  String get batchDlgOverwriteTitle => 'Overwrite existing preset?';

  @override
  String batchDlgOverwriteBody(String name) {
    return 'Update the rules in “$name”.';
  }

  @override
  String get batchDlgOverwrite => 'Overwrite';

  @override
  String get batchDlgManagePresets => 'Manage presets';

  @override
  String get batchDlgNoPresets => 'No saved presets';

  @override
  String get batchDlgDeletePreset => 'Delete preset';

  @override
  String get batchDlgDone => 'Done';

  @override
  String get batchDlgEditName => 'Edit name individually';

  @override
  String get batchDlgBaseName => 'Base name';

  @override
  String get batchDlgOverrideHelp => 'This name overrides the rule result';

  @override
  String batchDlgExtensionRetained(String extension) {
    return 'Extension .$extension is kept automatically';
  }

  @override
  String get batchDlgConfirm => 'Confirm';

  @override
  String get batchDlgHelp => 'Instructions';

  @override
  String get batchDlgClose => 'Close';

  @override
  String get batchDlgLoadPreset =>
      'Load preset (replaces rules and clears manual names)';

  @override
  String get batchDlgLoad => 'Load preset';

  @override
  String get batchDlgSaving => 'Saving…';

  @override
  String get batchDlgReset => 'Reset all rules and included items';

  @override
  String get batchDlgRuleInstructions =>
      'Rules run from top to bottom. Copy, move, or disable them. File extensions stay unchanged.';

  @override
  String get batchDlgSortName => 'Name';

  @override
  String get batchDlgSortCreated => 'Created';

  @override
  String get batchDlgSortModified => 'Modified';

  @override
  String get batchDlgSortSize => 'Size';

  @override
  String get batchDlgAscending => 'Ascending';

  @override
  String get batchDlgDescending => 'Descending';

  @override
  String get batchDlgFolderSort =>
      'Folders come first; same names are sorted by folder.';

  @override
  String get batchDlgAddRule => '＋ Add rule';

  @override
  String get batchDlgMaxRules => 'Maximum 50 rules';

  @override
  String get batchDlgPreviewWorking =>
      'Calculating preview… You can keep editing rules or cancel.';

  @override
  String get batchDlgSearch => 'Search original name, new name, or folder';

  @override
  String get batchDlgFilterAll => 'All';

  @override
  String get batchDlgFilterChanged => 'Changed';

  @override
  String get batchDlgFilterErrors => 'Issues';

  @override
  String get batchDlgFilterUnchanged => 'Unchanged';

  @override
  String get batchDlgFilterExcluded => 'Excluded';

  @override
  String get batchDlgParticipants => 'Choose included items';

  @override
  String get batchDlgIncludeAll => 'Include all';

  @override
  String get batchDlgOnlyFiles => 'Files only';

  @override
  String get batchDlgOnlyFolders => 'Folders only';

  @override
  String get batchDlgExcludeAll => 'Exclude all';

  @override
  String get batchDlgScope => 'Included items';

  @override
  String get batchDlgCopyList => 'Copy list';

  @override
  String get batchDlgConflictBlock => 'Name conflict: block execution';

  @override
  String get batchDlgConflictSuffix => 'Name conflict: append (2), (3)…';

  @override
  String get batchDlgNoMatches => 'No items match the filter';

  @override
  String get batchDlgRoot => 'Root';

  @override
  String get batchDlgFile => 'File';

  @override
  String get batchDlgFolder => 'Folder';

  @override
  String batchDlgTargetFolder(String folder) {
    return 'Target folder: $folder';
  }

  @override
  String get batchDlgEditNameTooltip => 'Edit name individually';

  @override
  String get batchDlgRestoreNameTooltip => 'Restore rule-generated name';

  @override
  String get batchDlgCopied => 'Full preview list copied (CSV)';

  @override
  String get batchDlgCopyFailed => 'Copy failed. Try again.';

  @override
  String get batchDlgHelpTitle => 'Batch rename instructions';

  @override
  String get batchDlgHelpDismiss => 'Got it';

  @override
  String get batchDlgRulesTab => 'Rules';

  @override
  String batchDlgPreviewTab(String count) {
    return 'Preview ($count)';
  }

  @override
  String batchDlgRenameCount(String count) {
    return 'Rename $count items';
  }

  @override
  String get batchDlgPresetLoadFailed =>
      'Could not load presets. You can still edit and run rules.';

  @override
  String get batchDlgPreviewFailed =>
      'Could not calculate preview. Adjust the rules and try again.';

  @override
  String batchDlgSavedName(String name) {
    return 'Preset saved: $name';
  }

  @override
  String batchDlgSaveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String get batchDlgPresetWriteFailed => 'The preset could not be saved.';

  @override
  String batchDlgDeleteFailed(String error) {
    return 'Delete failed: $error';
  }

  @override
  String get batchDlgSavePresetFallback => 'Save preset';

  @override
  String batchDlgPreviewSummary(
    String changes,
    String conflicts,
    String excluded,
  ) {
    return 'Preview · $changes changes · $conflicts issues · $excluded excluded';
  }

  @override
  String get batchDlgInvalidInput =>
      'Fix invalid rule inputs. The preview does not include them yet.';

  @override
  String get batchDlgConflictError =>
      'Conflicts or invalid names prevent applying. Adjust the rules.';

  @override
  String get batchDlgManualNameStatus => 'Manual name';

  @override
  String get batchDlgPendingRename => 'Ready to rename';

  @override
  String get batchDlgCsvHeader =>
      'Original path,Original name,Target path,Status';

  @override
  String get batchDlgHelpBody =>
      '1. Choose a preset or enable rules, then copy rules and adjust their order as needed.\n\n2. The preview shows the names that will be used. Search and filters affect display only. Unchecking an item excludes it and recalculates numbering. Edit a name individually or restore the rule result.\n\n3. Resolve all issues before running. Automatic suffixes handle duplicate names without overwriting files. Rename folders that exchange names in separate batches.\n\n4. You can stop later items during execution; the current item finishes first. The results page shows completed changes and lets you undo them. Undo is blocked if the list has changed since execution.\n\nThis changes names and folder paths only; file contents and extensions stay unchanged. Renaming a parent folder does not prevent checked children from being renamed, and renaming a parent moves its children with it.';

  @override
  String batchDlgPreviewCount(String count) {
    return 'Preview ($count)';
  }

  @override
  String get batchBuiltinPhoto => 'Photos: date and number';

  @override
  String get batchBuiltinCourse => 'Courses: consistent name and number';

  @override
  String get batchBuiltinDownloads => 'Downloads: clean whitespace';

  @override
  String get taskListDetail => 'Details';

  @override
  String get taskListOwnershipChecking => 'Confirming task ownership';

  @override
  String get taskListOwnershipFailed =>
      'Could not read task flow record; actions are unavailable';

  @override
  String get taskListViewFlow => 'View task flow';

  @override
  String get taskListPause => 'Pause';

  @override
  String get taskListClear => 'Clear task';

  @override
  String get taskListResume => 'Resume';

  @override
  String get taskListRetry => 'Retry';

  @override
  String get taskListDismissError => 'Dismiss error';

  @override
  String get taskListRemove => 'Remove from list';

  @override
  String get taskListSynthesisErrorTitle => 'Synthesis error details';

  @override
  String get taskListClose => 'Close';

  @override
  String get taskListOriginalExchange => 'Original request and response';

  @override
  String get taskListOriginalRequest => 'Original request body:';

  @override
  String get taskListOriginalResponse => 'Original response body:';

  @override
  String get taskFlowIoTypeText => 'Text';

  @override
  String get taskFlowIoTypeAudio => 'Audio';

  @override
  String get taskFlowIoTypeVideo => 'Video';

  @override
  String get taskFlowIoTypeImage => 'Image';

  @override
  String get taskFlowIoTypeLink => 'Link';

  @override
  String get taskFlowIoTypeFile => 'File';

  @override
  String get taskFlowIoTypeAny => 'Any';

  @override
  String get mermaidZoomOut => 'Zoom out';

  @override
  String get mermaidZoomIn => 'Zoom in';

  @override
  String get mermaidFullscreen => 'Fullscreen';

  @override
  String get mermaidSaveButton => 'Save';

  @override
  String get mermaidSourceButton => 'View source';

  @override
  String get mermaidDiagramSemantic => 'View diagram';

  @override
  String get taskFlowCardCatCatchDeletePersistError =>
      'Could not save CatCatch child task deletion state. Try again.';

  @override
  String get taskFlowCardSynthesisDeletePersistError =>
      'Could not save synthesis child task deletion state. Try again.';

  @override
  String get taskFlowCardBackgroundDeletePersistError =>
      'Could not save background child task deletion state. Try again.';

  @override
  String get mathParseError => 'Math parse error';

  @override
  String get mermaidEmptyPlaceholder => 'No Mermaid code to render';

  @override
  String get mathClose => 'Close';

  @override
  String get mermaidLoadTimeout =>
      'Mermaid loading timed out. Check your network and try again.';

  @override
  String get mermaidCdnLoadFailed =>
      'Could not load Mermaid. Check your network connection and try again.';

  @override
  String get mermaidLoadingDiagram => 'Loading diagram…';

  @override
  String get mermaidEngineInitFailed =>
      'Could not initialize the diagram renderer. Try again.';

  @override
  String get mermaidPageTimeout => 'Page load timed out. Try again.';

  @override
  String get mermaidCodeLoadFailed => 'Could not load diagram code. Try again.';

  @override
  String mermaidPageLoadFailed(String description) {
    return 'Page load failed: $description';
  }

  @override
  String get mermaidLoadingEngine => 'Loading rendering engine…';

  @override
  String get mermaidRenderErrorTitle => 'Diagram rendering error';

  @override
  String get taskFlowOutputVideoAudioDownstream =>
      'Video or audio (filtered by downstream)';

  @override
  String get taskFlowOutputUnknown => 'Unknown';

  @override
  String batchRunCancelledSummary(
    String label,
    String completed,
    String failed,
    String remaining,
  ) {
    return '$label stopped: $completed succeeded, $failed failed, $remaining remaining';
  }

  @override
  String mermaidRenderErrorPrefix(String message) {
    return 'Mermaid render error: $message';
  }

  @override
  String mermaidInitializeErrorPrefix(String message) {
    return 'Mermaid initialization error: $message';
  }

  @override
  String get mermaidResourceError =>
      'A resource in the Mermaid diagram failed to load.';

  @override
  String get taskFlowParamRecognitionModel => 'Recognition model';

  @override
  String get taskFlowParamSynthesisModel => 'Synthesis model';

  @override
  String get taskFlowParamSaveFolder => 'Save folder';

  @override
  String get taskFlowParamResourceSelection => 'Resource selection';

  @override
  String get taskFlowParamOutputType => 'Output type';

  @override
  String get taskFlowParamVideoFolder => 'Video save folder';

  @override
  String get taskFlowParamAudioFolder => 'Audio save folder';

  @override
  String get taskFlowParamExpectedDuration => 'Expected duration';

  @override
  String get taskFlowParamVoice => 'Voice';

  @override
  String get taskFlowParamSpeechRate => 'Speech rate';

  @override
  String get taskFlowParamAssistant => 'Assistant';

  @override
  String get taskFlowHintResourceSelection =>
      'Manual mode lets you choose. Automatic mode follows the existing rules. Ask when ambiguous selects automatically only when there is one safe choice; otherwise it opens the resource list for confirmation.';

  @override
  String get taskFlowHintOutputType =>
      'Choose video or audio explicitly. Follow downstream filters resources by the next block’s input type. If the next block accepts both types or there is no next block, both types are kept.';

  @override
  String get taskFlowHintExpectedDuration =>
      'Filter resources by video duration. Leave blank to skip filtering.';

  @override
  String get taskFlowHintVoice =>
      'Choose a voice. The matching synthesis model is selected automatically.';

  @override
  String get taskFlowUiUnsupportedBlockStep =>
      'This block type is no longer supported. Replace it or remove this step.';

  @override
  String taskFlowUiDownstreamTypeMismatch(String requiredType) {
    return 'The next block requires $requiredType. The downloader can output video or audio. Change the next step or output policy.';
  }

  @override
  String taskFlowUiAnyTypeMismatch(String source, String block) {
    return '$source has any type, but “$block” needs an explicit text, link, image, audio, video, or file type. Change the input type, move or replace the block, or undo the change.';
  }

  @override
  String taskFlowUiTypeMismatch(
    String source,
    String actualType,
    String block,
    String requiredType,
  ) {
    return '$source has $actualType, but “$block” requires $requiredType. Change the input type, move or replace the block, or undo the change.';
  }

  @override
  String get fileManagerSortFieldCreated => 'Created date';

  @override
  String get fileManagerSortFieldModified => 'Modified date';

  @override
  String get fileManagerSortFieldName => 'Name';

  @override
  String get fileManagerSortFieldSize => 'Size';

  @override
  String get fileManagerSortDateNewest => 'newest first';

  @override
  String get fileManagerSortDateOldest => 'oldest first';

  @override
  String get fileManagerSortSizeLargest => 'largest first';

  @override
  String get fileManagerSortSizeSmallest => 'smallest first';

  @override
  String get catcatchStatusRunning => 'Running';

  @override
  String get catcatchStatusCompleted => 'Completed';

  @override
  String get catcatchStatusFailed => 'Failed';

  @override
  String get catcatchStatusPaused => 'Paused';

  @override
  String get catcatchStatusWaiting => 'Waiting';

  @override
  String get catcatchStepFetching => 'Fetching webpage';

  @override
  String get catcatchStepAnalyzing => 'Analyzing media';

  @override
  String get catcatchStepParsingPlaylist => 'Parsing playlist';

  @override
  String get catcatchStepFiltering => 'Filtering by duration';

  @override
  String get catcatchStepUserSelecting => 'Waiting for selection';

  @override
  String get catcatchStepDownloading => 'Downloading';

  @override
  String get catcatchStepConverting => 'Converting/merging';

  @override
  String get catcatchStepSaving => 'Saving locally';

  @override
  String get bgStepConnectServer => 'Connecting to server';

  @override
  String get bgStepUploadImage => 'Uploading images';

  @override
  String get bgStepWaitRecognition => 'Waiting for recognition';

  @override
  String get bgStepParseResult => 'Parsing result';

  @override
  String get bgStepSaveFile => 'Saving file';

  @override
  String get bgStepUploadAudio => 'Uploading audio';

  @override
  String get bgStepTranscribing => 'Transcribing';

  @override
  String get bgStepReceiveResult => 'Receiving result';

  @override
  String get bgStepSeparateAudio => 'Separating audio';

  @override
  String get bgStepSaveToFile => 'Saving to file';

  @override
  String get bgStepSendRequest => 'Sending request';

  @override
  String get bgStepWaitReply => 'Waiting for reply';

  @override
  String get fileManagerSortNameAscending => 'A to Z';

  @override
  String get fileManagerSortNameDescending => 'Z to A';

  @override
  String get taskFlowValidationNoSteps =>
      'This task flow has no steps. Add a block first.';

  @override
  String get taskFlowValidationInputRequired =>
      'Add at least one input to run this task flow.';

  @override
  String get taskFlowValidationFlowRemoved =>
      'This task flow was deleted. Select it again.';

  @override
  String get taskFlowValidationInputTypeChanged =>
      'The initial input type changed. Choose the run input again.';

  @override
  String get taskFlowValidationSnapshotMissing =>
      'This older record has no run snapshot. Retry using the latest configuration.';

  @override
  String get taskFlowValidationAssistantModelMissing =>
      'The assistant model is missing or unavailable. Select a model on the chat page or set a default model for the assistant.';

  @override
  String get taskFlowValidationSavedFileUnavailable =>
      'A saved step file is missing, empty, or unreadable. Run the task flow again.';

  @override
  String get taskFlowValidationUnsupportedBlock =>
      'This block type is no longer supported. Replace or remove this step.';

  @override
  String taskFlowValidationDownstreamMismatch(String requiredType) {
    return 'The next block requires $requiredType. The downloader can output audio or video. Change the next step or output policy.';
  }

  @override
  String taskFlowValidationRequiredParameter(String parameter, String block) {
    return '“$parameter” is required for “$block”. Configure it in the block settings.';
  }

  @override
  String taskFlowValidationLegacyModel(String block) {
    return 'The legacy model selection needs confirmation. Choose the model again in “$block” settings.';
  }

  @override
  String taskFlowValidationModelUnavailable(String block) {
    return 'The model is missing or unavailable from its provider. Choose it again in “$block” settings and check the provider URL and key.';
  }

  @override
  String taskFlowValidationAssistantUnavailable(String block) {
    return 'The assistant is missing or was deleted. Choose it again in “$block” settings.';
  }

  @override
  String get taskFlowValidationAssistantModelUnavailable =>
      'The assistant model was deleted or its provider configuration is unavailable. Choose a model again in assistant settings.';

  @override
  String taskFlowValidationPolicyInvalid(String block) {
    return 'The resource selection policy or output type is invalid. Choose it again in “$block” settings.';
  }

  @override
  String taskFlowValidationOutputInvalid(String block) {
    return 'The output type is invalid. Choose it again in “$block” settings.';
  }

  @override
  String taskFlowValidationResourcePolicyInvalid(String block) {
    return 'The resource selection policy is invalid. Choose it again in “$block” settings.';
  }

  @override
  String taskFlowValidationInputFileUnavailable(String index) {
    return 'Input $index: The file is missing, empty, or unreadable. Choose it again.';
  }

  @override
  String taskFlowValidationInputUrlInvalid(String index) {
    return 'Input $index: Enter a valid HTTP or HTTPS link.';
  }

  @override
  String taskFlowValidationInputError(String index, String error) {
    return 'Input $index: $error';
  }

  @override
  String get batchRuleValidationMaxRules => 'At most 50 rules are allowed.';

  @override
  String get batchRuleValidationDigits =>
      'The number of digits must be from 1 to 12.';

  @override
  String get batchRuleValidationNumberRange =>
      'The starting number and step must be within ±999,999,999.';

  @override
  String get batchRuleValidationReplacementLength =>
      'The replacement rule is too long.';

  @override
  String get batchRuleValidationRegex => 'The regular expression is invalid.';

  @override
  String get batchRuleValidationDeleteIndex =>
      'The deletion position must start at 1.';

  @override
  String get batchRuleValidationInsertLength =>
      'The inserted text is too long.';

  @override
  String get batchRuleValidationTemplateNumber =>
      'Invalid template number settings: digits must be 1 to 12 and start/step within ±999,999,999.';

  @override
  String get batchRuleValidationTemplateLength => 'The template is too long.';

  @override
  String get batchRuleValidationTemplateVariable =>
      'Unknown template variable or an unclosed brace.';

  @override
  String get batchRuleTypeNumber => 'Add numbering';

  @override
  String get batchRuleTypeReplace => 'Find and replace';

  @override
  String get batchRuleTypeInsert => 'Insert text';

  @override
  String get batchRuleTypeDelete => 'Delete characters';

  @override
  String get batchRuleTypeCase => 'Change case';

  @override
  String get batchRuleTypeTemplate => 'Name template';

  @override
  String get batchRuleTypeCleanup => 'Clean whitespace';

  @override
  String taskFlowValidationInputEmpty(String index) {
    return 'Input $index: Enter text or choose a file.';
  }

  @override
  String taskFlowValidationImageTooLarge(String index) {
    return 'Input $index: The image is over 20 MB. Choose a smaller image.';
  }

  @override
  String taskFlowValidationAttachmentTooLarge(String index) {
    return 'Input $index: The attachment is over 10 MB. Choose a smaller file.';
  }

  @override
  String taskFlowValidationFileTypeMismatch(
    String index,
    String actualType,
    String requiredType,
  ) {
    return 'Input $index: The file is $actualType, but $requiredType is required. Choose another file.';
  }

  @override
  String taskFlowValidationSvgUnsupported(String index) {
    return 'Input $index: Assistant chat does not support SVG image attachments. Convert it to PNG or JPEG.';
  }

  @override
  String taskFlowValidationImageMimeUnsupported(String index, String mime) {
    return 'Input $index: Assistant chat does not support $mime image attachments. Convert it to PNG, JPEG, GIF, or WebP.';
  }

  @override
  String taskFlowValidationAudioMimeUnsupported(String index, String mime) {
    return 'Input $index: Assistant chat does not support $mime audio attachments. Convert it to MP3, WAV, or M4A.';
  }

  @override
  String taskFlowValidationEndpointMediaUnsupported(String index, String type) {
    return 'Input $index: This Anthropic chat format does not support $type attachments. Choose an assistant that supports this media.';
  }

  @override
  String taskFlowValidationEndpointPdfOnly(String index) {
    return 'Input $index: This Anthropic chat format supports only image and PDF attachments. Choose a supported file.';
  }

  @override
  String taskFlowValidationImageCompressionFailed(String index) {
    return 'Input $index: Assistant chat could not compress the image below 10 MB. Choose a smaller image.';
  }

  @override
  String taskFlowValidationTextEncodingFailed(String index) {
    return 'Input $index: The text attachment is not valid UTF-8. Convert it and try again.';
  }

  @override
  String get assistantParamValueTypeString => 'String';

  @override
  String get assistantParamValueTypeNumber => 'Number';

  @override
  String get assistantParamValueTypeBoolean => 'Boolean';

  @override
  String get assistantParamValueTypeJson => 'JSON';

  @override
  String get providerRequiredFields =>
      'Provider name, API URL, and key are required.';

  @override
  String get providerJsonSizePositive =>
      'Request JSON size must be a positive MiB value.';

  @override
  String get providerCustomParamRequired =>
      'Custom parameter name and value are required.';

  @override
  String providerParamNameInvalid(String name) {
    return 'Parameter name is invalid (dot-separated segments cannot be empty): $name';
  }

  @override
  String providerParamAlreadyExists(String name) {
    return 'Parameter already exists: $name';
  }

  @override
  String providerParamInvalidJson(String name, String value) {
    return 'Default value for parameter \"$name\" is not valid JSON: $value';
  }

  @override
  String providerParamOptionsRequired(String name) {
    return 'Numeric options for parameter \"$name\" cannot be empty.';
  }

  @override
  String providerParamInvalidNumber(String name, String value) {
    return 'Value for parameter \"$name\" is not a valid number: $value';
  }

  @override
  String get providerReasoningIncomplete =>
      'Complete the reasoning toggle before enabling other reasoning parameters.';

  @override
  String providerReasoningError(String error) {
    return 'Reasoning parameter error: $error';
  }

  @override
  String providerParamNameConflict(String name) {
    return 'Reasoning and custom parameters have the same name: $name';
  }

  @override
  String get providerMaxTokensMissing =>
      'Maximum output tokens is enabled, but no value was entered.';

  @override
  String get providerMaxTokensPositive =>
      'Maximum output tokens must be a positive integer.';

  @override
  String get providerSeedInteger => 'Random seed must be an integer.';

  @override
  String get providerNotConfigured => 'Not set';

  @override
  String get providerAudioChunkingTitle => 'Audio chunking';

  @override
  String get providerAudioChunkingHint =>
      'Smart chunking analyzes the audio and candidate cuts, preferring sentence endings. Chunks do not overlap.';

  @override
  String get providerChunkingMode => 'Chunking method';

  @override
  String get providerChunkNone => 'No chunking';

  @override
  String get providerChunkSmart => 'Smart chunking (recommended)';

  @override
  String get providerChunkFixedDuration => 'Fixed-duration chunks';

  @override
  String get providerChunkFixedSize => 'Fixed-size chunks';

  @override
  String get providerCompressionAuto => 'Automatic · lossless preferred';

  @override
  String get providerCompressionAutoDescription =>
      'Sends the original when it fits the limit; tries lossless FLAC when it exceeds the limit.';

  @override
  String get providerCompressionTitle => 'Compression encoding';

  @override
  String get providerCompressionHint =>
      'When enabled, the general fallback first compresses the full WAV. If the encoded file or request body still exceeds the limit, the source PCM is chunked and encoded. Chunks are encoded again as they are sent to keep memory use bounded.';

  @override
  String get providerCompressionMode => 'Compression method';

  @override
  String get providerCompressionNone => 'None (send as is)';

  @override
  String get providerCompressionAdpcm => 'ADPCM (~4x compression)';

  @override
  String get providerCompressionFlac => 'FLAC (lossless, ~2x, recommended)';

  @override
  String get providerCompressionAdpcmDescription =>
      'IMA ADPCM, lossy 4:1 compression. Pure Dart implementation; audio quality suits transcription.';

  @override
  String get providerCompressionFlacDescription =>
      'Lossless FLAC compression, implemented in pure Dart. Reduces size by about half.';

  @override
  String get providerCompressionWavDescription =>
      'No compression; send as a WAV file.';

  @override
  String get providerLlmParams => 'LLM parameters';

  @override
  String get providerEnabledParamsHelp =>
      'Enabled parameters are sent as defaults in API requests.';

  @override
  String get providerTemperatureLabel => 'Temperature';

  @override
  String get providerTemperatureHelp =>
      'Controls output randomness; higher values are more creative.';

  @override
  String get providerTopPHelp =>
      'Nucleus sampling parameter that controls cumulative probability for word selection.';

  @override
  String get providerFrequencyPenaltyLabel => 'Frequency penalty';

  @override
  String get providerFrequencyPenaltyHelp =>
      'Reduces repeated words; negative values increase repetition.';

  @override
  String get providerPresencePenaltyLabel => 'Presence penalty';

  @override
  String get providerPresencePenaltyHelp =>
      'Encourages new topics; negative values encourage returning to previous topics.';

  @override
  String get providerMaxOutputTokensLabel => 'Maximum output tokens';

  @override
  String providerOptionalExample(String example) {
    return 'Optional, e.g. $example';
  }

  @override
  String get providerResponseTokensHelp =>
      'Maximum number of tokens generated per response.';

  @override
  String get providerSeedLabel => 'Random seed';

  @override
  String get providerSeedHelp => 'Set this to make output reproducible.';

  @override
  String get providerChunkSmartDescription =>
      'Analyzes audio and candidate cuts, preferring sentence endings or long silences without overlap. Defaults: 20s minimum / 45s target / 60s maximum. Used only by the general fallback; compression chunking supports PCM WAV only.';

  @override
  String get providerChunkDurationDescription =>
      'Splits every N seconds (60 by default). Simple, but may cut off speech. Used only by the general fallback; compression chunking supports PCM WAV only.';

  @override
  String get providerChunkSizeDescription =>
      'Initially splits by audio data size, then refines by encoded file and request body size. Used only by the general fallback; compression chunking supports PCM WAV only.';

  @override
  String get providerChunkNoneDescription =>
      'No chunking. The file is rejected if it exceeds the limit after full compression.';

  @override
  String get providerNameLabel => 'Provider name';

  @override
  String get providerNameHint => 'Enter provider name';

  @override
  String get providerApiUrlLabel => 'API URL';

  @override
  String get providerApiUrlHint => 'Enter the full API endpoint URL';

  @override
  String providerApiKeyHint(String hint) {
    return 'Hint: $hint';
  }

  @override
  String get providerEndpointTypeLabel => 'Endpoint type';

  @override
  String get providerEndpointOpenAi => 'OpenAI compatible (Chat Completions)';

  @override
  String get providerEndpointAnthropic => 'Anthropic format (Messages API)';

  @override
  String get providerAnthropicEndpointHelp =>
      'Uses the official Anthropic Messages API format (x-api-key header). API URL example: https://api.anthropic.com/v1/messages';

  @override
  String get providerOpenAiEndpointHelp =>
      'Uses the official OpenAI Chat Completions compatible format (Bearer header). API URL example: https://api.openai.com/v1/chat/completions';

  @override
  String get providerRequestJsonDefault => 'Default request JSON size';

  @override
  String get providerUseAppDefault => 'Leave empty to use the app default';

  @override
  String get providerModelJsonBudgetHelp =>
      'Models can override this value. If neither the provider nor model sets it, the default is 20 MiB.';

  @override
  String get providerRequestParamsHelp =>
      'Requests use all enabled provider and model parameters. When names overlap, the model value takes precedence.';

  @override
  String get providerUploadSettings => 'Upload settings';

  @override
  String get providerUploadMethodHelp =>
      'Audio upload methods and size limits vary by provider.';

  @override
  String get providerUploadMethod => 'Upload method';

  @override
  String get providerMultipart => 'Multipart (general)';

  @override
  String get providerUrlUpload => 'URL';

  @override
  String get providerMaxUploadSize => 'Maximum upload size';

  @override
  String get providerFallbackStrategy => 'Fallback strategy';

  @override
  String get providerFallbackMethod => 'Fallback method';

  @override
  String get providerPreprocessing => 'Audio preprocessing';

  @override
  String get providerPreprocessingHelp =>
      'Reduces audio file size, but resampling can change the audio and may affect transcription accuracy.';

  @override
  String get providerPreprocessingMethod => 'Preprocessing method';

  @override
  String get providerUploadMultipartHelp =>
      'Direct multipart/form-data upload. The request body includes audio, form fields, and multipart boundaries.';

  @override
  String get providerUploadBase64Help =>
      'Sends Base64 in JSON, which can bypass some providers’ multipart-specific limits. Base64 expansion and JSON fields count toward the upload limit.';

  @override
  String get providerUploadUrlHelp =>
      'Provide a public URL for the provider to download. Supports very large files (e.g. Together AI 1 GB).';

  @override
  String get providerUploadBudgetHelp =>
      'This value triggers raw-audio fallback and limits the final request body. The app checks raw audio, encoded files, and upload size. Multipart includes form fields and boundaries; Base64 JSON includes encoding expansion and fields. The 25 MB default matches the OpenAI audio API limit.';

  @override
  String get providerFallbackTriggerHelp =>
      'Triggered when raw audio or the complete request body exceeds its limit. Specific fallback (Base64) takes priority over general fallback (compression/chunking).';

  @override
  String get providerFallbackNone => 'None (reject immediately)';

  @override
  String get providerFallbackSpecific => 'Specific fallback (Base64)';

  @override
  String get providerFallbackGeneric =>
      'General fallback (compression/chunking)';

  @override
  String get providerFallbackAll => 'Try all (recommended)';

  @override
  String get providerFallbackSpecificHelp =>
      'Try Base64 JSON. Send only if the request body, including Base64 expansion and JSON fields, fits the limit.';

  @override
  String get providerFallbackGenericHelp =>
      'If enabled, compress the full WAV first. If it still exceeds the limit and chunking is enabled, split the source PCM and encode each chunk. PCM WAV only.';

  @override
  String get providerFallbackAllHelp =>
      'Try Base64 within the request-body limit first. Then, if enabled, compress the full WAV; if it still exceeds the limit and chunking is enabled, split the source PCM and encode each chunk. PCM WAV only.';

  @override
  String get providerFallbackRejectHelp =>
      'Reject the file if it exceeds the limit; do not try a fallback.';

  @override
  String get providerPreprocessNone => 'None';

  @override
  String get providerPreprocessResample => 'WAV resampling (16 kHz mono)';

  @override
  String get providerPreprocessResampleHelp =>
      'Resamples to 16 kHz and mixes to mono; this can change the audio.';

  @override
  String get providerPreprocessNoneHelp => 'No preprocessing; send as is.';

  @override
  String get assistantDefaultsScopeHelp =>
      'Default model and tools apply only to new conversations created under this assistant. Existing conversations keep their own settings. Tool output truncation applies to all conversations.';

  @override
  String get assistantDefaultModelTitle => 'Default model';

  @override
  String get assistantDefaultModelHelp =>
      'Model used for new conversations; leave unset to let the conversation choose.';

  @override
  String get assistantNoDefault => 'Not set';

  @override
  String get assistantNoModelsAvailable =>
      'No models available. Configure an LLM provider in Settings.';

  @override
  String get assistantDefaultToolsTitle => 'Default enabled tools';

  @override
  String get assistantDisabledToolsHelp =>
      'Disabled tools will not be enabled automatically in new conversations.';

  @override
  String get assistantUnconfiguredToolsHelp =>
      'Default tools are not configured. New conversations will enable all tools automatically.';

  @override
  String get assistantEnableAll => 'Enable all';

  @override
  String get assistantDisableAll => 'Disable all';

  @override
  String get assistantNoToolsAvailable => 'No tools available';

  @override
  String get assistantTruncateToolOutput => 'Tool output truncation';

  @override
  String get assistantTruncateToolOutputHelp =>
      'Maximum characters in each tool result before it is sent to the model. Applies to all conversations under this assistant.';

  @override
  String get assistantEnableTruncation => 'Enable truncation';

  @override
  String assistantTruncatedTo(String count) {
    return 'Long results are truncated to $count characters';
  }

  @override
  String get assistantSendFullResult =>
      'Send full result (no model-input truncation)';

  @override
  String get assistantMaxCharacters => 'Maximum characters';

  @override
  String get assistantCharactersNotTokens => 'Unit: characters (not tokens)';

  @override
  String assistantDefaultCharacterCount(String count) {
    return 'Default: $count';
  }

  @override
  String assistantCharacterRange(String minimum, String maximum) {
    return 'Valid range: $minimum–$maximum characters';
  }

  @override
  String get assistantNewConversationPreview => 'New conversation preview';

  @override
  String assistantEnabledToolCount(String enabled, String total) {
    return '$enabled / $total enabled';
  }

  @override
  String get assistantAllToolsAutoEnabled =>
      'All tools are enabled automatically (not configured)';

  @override
  String get assistantMoreActions => 'More actions';

  @override
  String get assistantChooseEmoji => 'Choose emoji';

  @override
  String get assistantNameLabel => 'Assistant name';

  @override
  String get assistantDescriptionOptional => 'Description (optional)';

  @override
  String get assistantSelectionTitle => 'Choose an assistant';

  @override
  String get assistantMarketTooltip => 'Assistant marketplace';

  @override
  String get assistantDefaultPrompt =>
      'You are a helpful AI assistant. Answer the user\'s questions clearly and helpfully.';

  @override
  String get assistantCreateNew => 'Create assistant';

  @override
  String get assistantEmptyState =>
      'No assistants yet. Create one to get started.';

  @override
  String get assistantCreate => 'Create';

  @override
  String get assistantReorderHint =>
      'Long-press and drag to reorder assistants';

  @override
  String get assistantNewNameHint => 'Enter assistant name';

  @override
  String get assistantNewDescriptionHint =>
      'Briefly describe what this assistant does';

  @override
  String get assistantDeleteTitle => 'Delete assistant';

  @override
  String assistantDeleteConfirmation(String name) {
    return 'Delete assistant “$name”? This action cannot be undone.';
  }

  @override
  String get assistantEditTitle => 'Edit assistant';

  @override
  String get assistantBasicTab => 'Basic settings';

  @override
  String get assistantParametersTab => 'Parameters';

  @override
  String get assistantDefaultsTab => 'Defaults';

  @override
  String get assistantAddCustomParameter => 'Add custom parameter';

  @override
  String get assistantEditCustomParameter => 'Edit custom parameter';

  @override
  String get assistantParameterName => 'Parameter name';

  @override
  String get assistantParameterNameHint => 'e.g. top_k or provider.only';

  @override
  String get assistantParameterNameInvalid =>
      'Invalid parameter name (dot-separated segments cannot be empty)';

  @override
  String get assistantParameterType => 'Type';

  @override
  String get assistantValue => 'Value';

  @override
  String get assistantTrueFalseHint => 'true or false';

  @override
  String get assistantNumberHint => 'Enter a number';

  @override
  String assistantJsonHint(String example) {
    return 'e.g. $example';
  }

  @override
  String get assistantValueHint => 'Enter a value';

  @override
  String get assistantCancel => 'Cancel';

  @override
  String get assistantSave => 'Save';

  @override
  String get assistantParamOverrideHelp =>
      'When enabled, assistant parameters override model parameters; when disabled, model parameters are used.';

  @override
  String get assistantTemperature => 'Temperature';

  @override
  String get assistantMaxTokens => 'Maximum tokens';

  @override
  String get assistantMaxToolCalls => 'Maximum tool calls';

  @override
  String assistantRounds(String count) {
    return '$count rounds';
  }

  @override
  String get assistantUnlimited => 'Unlimited';

  @override
  String get assistantStreamOutput => 'Stream output';

  @override
  String get assistantFrequencyPenalty => 'Frequency penalty';

  @override
  String get assistantPresencePenalty => 'Presence penalty';

  @override
  String get assistantRandomSeed => 'Random seed';

  @override
  String get assistantNotSet => 'Not set';

  @override
  String get assistantSeedValue => 'Seed value';

  @override
  String get assistantIntegerSeedHint => 'Enter an integer seed';

  @override
  String get assistantWebSearch => 'Web search';

  @override
  String get assistantAddParameter => 'Add parameter';

  @override
  String get assistantNoCustomParameters => 'No custom parameters';

  @override
  String get assistantRoundsLabel => 'Rounds';

  @override
  String get modelCreateTitle => 'Add model';

  @override
  String get modelEditTitle => 'Edit model';

  @override
  String get modelDiscardTitle => 'Discard changes?';

  @override
  String get modelDiscardBody => 'You have unsaved changes. Discard them?';

  @override
  String get modelNameLabel => 'Model name';

  @override
  String get modelNameHint => 'Enter a display name (optional)';

  @override
  String get modelIdLabel => 'Model ID';

  @override
  String modelIdExample(String id) {
    return 'e.g. $id';
  }

  @override
  String get modelIdRequired => 'Model ID is required.';

  @override
  String get modelCustomParamRequired =>
      'Custom parameter name and default value are required.';

  @override
  String modelParamDuplicate(String name) {
    return 'Parameter already exists: $name';
  }

  @override
  String modelParamReserved(String name) {
    return 'Reserved OCR parameter name: $name';
  }

  @override
  String get modelParamName => 'Parameter name';

  @override
  String get modelParamDefaultValue => 'Default parameter value';

  @override
  String get modelParamDelete => 'Delete parameter';

  @override
  String modelParamJsonInvalid(String name, String value) {
    return 'Default value for parameter \"$name\" is not valid JSON: $value';
  }

  @override
  String get modelAddParameter => 'Add parameter';

  @override
  String get modelNoCustomParams => 'No custom parameters';

  @override
  String get modelBasicSettings => 'Basic settings';

  @override
  String get modelDiscardCancel => 'Cancel';

  @override
  String get modelSave => 'Save';

  @override
  String get modelUnsavedMaxTokens =>
      'Maximum output tokens is enabled but has no value.';

  @override
  String get modelMaxTokensPositive =>
      'Maximum output tokens must be a positive integer.';

  @override
  String get modelSeedInteger => 'Random seed must be an integer.';

  @override
  String get modelContextLengthRequired => 'Context length is required.';

  @override
  String get modelContextLengthPositive =>
      'Context length must be a positive integer.';

  @override
  String get modelAsrLanguageCode => 'Language code (Language)';

  @override
  String get modelAsrLanguageHint => 'e.g. zh, en, ja';

  @override
  String get modelAsrLanguageHelp =>
      'ISO-639-1 language code; leave empty for automatic detection.';

  @override
  String get modelTemperature => 'Temperature';

  @override
  String get modelTemperatureHelp =>
      'Controls output randomness; a lower value is recommended.';

  @override
  String get modelAsrPrompt => 'Prompt';

  @override
  String get modelAsrPromptHint => 'Enter a context prompt (optional)';

  @override
  String get modelAsrPromptHelp =>
      'Provide context to improve transcription accuracy, such as a list of specialist terms.';

  @override
  String get modelAsrParams => 'ASR parameters';

  @override
  String get modelEnabledParamsHelp =>
      'Enabled parameters are sent as defaults in API requests.';

  @override
  String get modelAsrResponseFormat => 'Response format';

  @override
  String get modelAsrResponseHelp => 'Format of the returned transcription.';

  @override
  String get modelAsrTimestampGranularity => 'Timestamp granularity';

  @override
  String get modelAsrVerboseHelp =>
      'Available only when response_format is verbose_json.';

  @override
  String get modelNoTrim => 'No trimming';

  @override
  String get modelAudioTrimTitle => 'Audio trimming';

  @override
  String get modelAudioTrimHelp => 'Choose how to trim the audio.';

  @override
  String get modelDeleteTrimPreset => 'Delete trim preset';

  @override
  String modelDeleteTrimConfirmation(String name) {
    return 'Delete trim preset \"$name\"?';
  }

  @override
  String get modelAddTrimPreset => 'Add custom trim';

  @override
  String get modelPlayTestAudio => 'Play test audio';

  @override
  String get modelPlayingTestAudio => 'Playing...';

  @override
  String get modelParamExists => 'Parameter already exists';

  @override
  String get asrModelIdExample => 'e.g. whisper-1';

  @override
  String get asrPromptLabel => 'Prompt';

  @override
  String get asrResponseFormatJson => 'json – JSON';

  @override
  String get asrResponseFormatText => 'text – Plain text';

  @override
  String get asrResponseFormatSrt => 'srt – Subtitles';

  @override
  String get asrResponseFormatVtt => 'vtt – Subtitles';

  @override
  String get asrResponseFormatVerbose =>
      'verbose_json – Detailed JSON (includes timestamps)';

  @override
  String get asrVerboseTimestampHelp =>
      'Selecting verbose_json enables the timestamp granularity option below.';

  @override
  String get asrTimestampSegment => 'segment – Segment level';

  @override
  String get asrTimestampWord => 'word – Word level';

  @override
  String get asrWordTimestampHelp =>
      'Word-level timestamps may be less accurate than segment-level timestamps.';

  @override
  String get reasoningAddOptionValue => 'Add option value';

  @override
  String get reasoningEditOptionValue => 'Edit option value';

  @override
  String get reasoningOptionExample => 'e.g. low, medium, high';

  @override
  String get reasoningOptionSelectionHelp =>
      'Tap a chip to select or clear it. Selected values are sent; drag to reorder. Provider values cannot be deleted, but can be hidden by clearing them.';

  @override
  String get reasoningAddOption => 'Add option';

  @override
  String get reasoningCurrentProvider => 'Current: provider';

  @override
  String get reasoningCurrentModel => 'Current: model custom';

  @override
  String get reasoningAddEffortValue => 'Add reasoning effort value';

  @override
  String get reasoningEffortExample => 'e.g. max, ultra, deep';

  @override
  String get reasoningAddToggle => 'Add reasoning toggle';

  @override
  String get reasoningToggle => 'Reasoning toggle';

  @override
  String get reasoningResetParameter => 'Reset this parameter';

  @override
  String get reasoningDisableToggle => 'Disable reasoning toggle';

  @override
  String get reasoningEnableToggle => 'Enable reasoning toggle';

  @override
  String reasoningParameterNameSource(String source) {
    return 'Parameter name ($source)';
  }

  @override
  String get reasoningNameExample => 'e.g. thinking.type, reasoning';

  @override
  String get reasoningBooleanHelp =>
      'Boolean parameters need no value; the chat panel provides an on/off switch.';

  @override
  String get reasoningOnValue => 'Value when enabled';

  @override
  String get reasoningOnExample => 'e.g. enabled, true';

  @override
  String get reasoningOffValue => 'Value when disabled';

  @override
  String get reasoningOffExample => 'e.g. disabled, false';

  @override
  String reasoningToggleValuesHelp(String onValue, String offValue) {
    return 'When enabled, sends “$onValue”; when disabled, sends “$offValue”.';
  }

  @override
  String get reasoningAddEffort => 'Add reasoning effort';

  @override
  String get reasoningFillToggleFirst => 'Complete the reasoning toggle first';

  @override
  String get reasoningFillToggleBeforeEffort =>
      'Complete the reasoning toggle before configuring reasoning effort.';

  @override
  String get reasoningAddValue => 'Add value';

  @override
  String get reasoningJsonValue => 'JSON value';

  @override
  String reasoningJsonExample(String example) {
    return 'e.g. $example';
  }

  @override
  String get reasoningSelectedChipHelp =>
      'Tap a chip to select or clear it. Selected values appear in the chat reasoning panel; drag to reorder. Provider values cannot be deleted, but can be hidden.';

  @override
  String get reasoningAddParameter => 'Add reasoning parameter';

  @override
  String get reasoningToggleIncomplete =>
      'Complete the reasoning toggle before configuring reasoning effort.';

  @override
  String get llmContextLength => 'Context length';

  @override
  String get llmContextHint => 'Enter context length';

  @override
  String get llmContextHelp =>
      'Maximum context window size for the model (tokens).';

  @override
  String get llmReasoningParams => 'Reasoning parameters';

  @override
  String get llmReasoningHelp =>
      'Configure reasoning parameters for chat. The reasoning toggle controls its parameter name and on/off values. Add reasoning effort values, reorder them, and select which values appear in the chat panel. Provider values are synchronized when this page opens. These settings control model parameter availability; the chat panel toggle is managed separately.';

  @override
  String get llmAddReasoningParam => 'Add reasoning parameter';

  @override
  String get llmCustomEndpointType => 'Custom endpoint type';

  @override
  String get llmInheritEndpointType =>
      'When disabled, use the endpoint type from provider settings.';

  @override
  String get llmEndpointType => 'Endpoint type';

  @override
  String get llmEndpointOpenAi => 'OpenAI compatible (Chat Completions)';

  @override
  String get llmEndpointAnthropic => 'Anthropic format (Messages API)';

  @override
  String get llmEndpointHelp =>
      'The endpoint type must match the provider API URL. Changing it affects the format used for new conversations with this model.';

  @override
  String get llmTopPHelp =>
      'Nucleus sampling parameter; controls cumulative probability for word selection.';

  @override
  String get llmFrequencyPenaltyLabel => 'Frequency penalty';

  @override
  String get llmFrequencyPenaltyHelp =>
      'Reduces repetition; negative values increase it.';

  @override
  String get llmPresencePenaltyLabel => 'Presence penalty';

  @override
  String get llmPresencePenaltyHelp =>
      'Encourages new topics; negative values encourage repetition.';

  @override
  String get llmMaxTokensHint => 'Optional, e.g. 4096';

  @override
  String get llmTokensPerResponse => 'Maximum tokens generated per response.';

  @override
  String get llmSeedLabel => 'Random seed (Seed)';

  @override
  String get llmSeedHint => 'Optional, e.g. 42';

  @override
  String get llmSeedHelp => 'Setting this makes output reproducible.';

  @override
  String get llmInheritedCustomHelp =>
      'Provider custom parameters are shown here and synchronized whenever this page opens.';

  @override
  String get llmBooleanParamHelp => 'Boolean parameters do not need a value.';

  @override
  String get modelContextReq => 'Context length is required.';

  @override
  String get modelContextPositive =>
      'Context length must be a positive integer.';

  @override
  String modelParamNameInvalid(String name) {
    return 'Invalid parameter name (dot-separated segments cannot be empty): $name';
  }

  @override
  String modelParamFinite(String name, String valueLabel, String value) {
    return 'Parameter \"$name\" $valueLabel must be a finite number: $value';
  }

  @override
  String get modelReasoningIncomplete =>
      'Complete the reasoning toggle before enabling other reasoning parameters.';

  @override
  String get modelReasoningOptionsRequired =>
      'Add at least one option value to the reasoning parameter.';

  @override
  String modelReasoningError(String error) {
    return 'Reasoning parameter error: $error';
  }

  @override
  String modelReasoningDuplicate(String name) {
    return 'Duplicate reasoning parameter: $name';
  }

  @override
  String modelReasoningCustomDuplicate(String name) {
    return 'Reasoning and custom parameters share the name: $name';
  }

  @override
  String get modelSeedRequired => 'Random seed is enabled but empty.';

  @override
  String get ocrParamsTitle => 'OCR parameters';

  @override
  String get ocrParamsHelp =>
      'Uses the OpenAI-compatible vision Chat Completions format. Parameters below are optional; unset or disabled parameters are not sent. Add provider-specific parameters below if supported by its API.';

  @override
  String get ocrRequestSizeOverride => 'Request JSON size override';

  @override
  String get ocrInheritProvider => 'Leave empty to inherit provider settings';

  @override
  String get ocrBudgetDefault =>
      'When empty, inherits provider settings; if the provider has no value, the default is 20 MiB.';

  @override
  String ocrBudgetValue(String size) {
    return 'When empty, inherits provider settings ($size MiB); if the provider has no value, the default is 20 MiB.';
  }

  @override
  String audioTrimDirection(String direction, String seconds) {
    return 'Trim $direction ${seconds}s';
  }

  @override
  String audioTrimBeginning(String seconds) {
    return 'Trim the first ${seconds}s';
  }

  @override
  String get audioTrimNone => 'Do not trim audio';

  @override
  String get trimNameLabel => 'Trim method name *';

  @override
  String get trimNameHint => 'e.g. silence trimming';

  @override
  String get trimDurationLabel => 'Trim duration (seconds) *';

  @override
  String get trimDurationHint => 'e.g. 0.123';

  @override
  String get trimNameAndDurationRequired => 'Name and duration are required.';

  @override
  String get trimDurationInvalid => 'Enter a valid positive duration.';

  @override
  String get testAudioHostMissing => 'Host is not configured.';

  @override
  String get testAudioKeyMissing => 'Key is not configured.';

  @override
  String testAudioContentTypeError(String contentType) {
    return 'Response Content-Type is $contentType, not audio.';
  }

  @override
  String get testAudioEmpty => 'The server returned empty audio data.';

  @override
  String testAudioTimeoutConnection(String details) {
    return 'Connection timed out. Check your network. $details';
  }

  @override
  String testAudioTimeoutReceive(String details) {
    return 'Receive timed out; the server responded too slowly. $details';
  }

  @override
  String testAudioRequestCancelled(String details) {
    return 'Request cancelled. $details';
  }

  @override
  String testAudioNetworkError(String message) {
    return 'Network error: $message';
  }

  @override
  String get testAudioNoBody => 'No response body';

  @override
  String testAudioCorsHelp(String details) {
    return 'Unable to connect to server. On web, this may be caused by CORS or an incorrect API URL. Check the provider API URL and whether the server allows cross-origin requests. $details';
  }

  @override
  String get trimModelNameHint =>
      'A friendly name for display and identification, e.g. \"GPT-4o Mini TTS\". Use different names to distinguish models from the same provider.';

  @override
  String get trimModelIdHelp =>
      'Unique identifier used in API calls, e.g. \"gpt-4o-mini-tts\". It must match the model ID provided by the vendor.';

  @override
  String get ttsVoiceRangeTitle => 'Volume range';

  @override
  String get ttsMinVolume => 'Minimum volume';

  @override
  String get ttsMaxVolume => 'Maximum volume';

  @override
  String get ttsSpeedRangeTitle => 'Speed range';

  @override
  String get ttsMinSpeed => 'Minimum speed';

  @override
  String get ttsMaxSpeed => 'Maximum speed';

  @override
  String get ttsMaxAudioLength => 'Maximum audio length per request *';

  @override
  String get ttsAudioLengthHint => 'e.g. 1000';

  @override
  String get ttsNoVoices => 'No voices. Tap to edit.';

  @override
  String get ttsInstructionSupported =>
      'Model supports the instruction parameter';

  @override
  String get ttsInstructionHelp =>
      'When enabled, TTS requests can include instructions for tone, emotion, speaking speed, and more.';

  @override
  String get ttsStreamSupported => 'Model supports streaming output';

  @override
  String get ttsStreamHelp =>
      'Enables this model for streaming scenarios. Confirm the model supports streaming before enabling.';

  @override
  String modelParamBooleanExpected(String name, String value) {
    return 'Parameter “$name” must be true or false: $value';
  }

  @override
  String get ttsMaxAudioLengthRequired =>
      'Maximum audio length per request is required; enter a positive integer.';

  @override
  String get asrLanguageExample => 'e.g. zh, en, ja';

  @override
  String get llmReasoningFullHelp =>
      'The reasoning toggle controls whether reasoning is sent and lets you define the parameter name and on/off values. There is one reasoning-effort parameter. Select values and drag to reorder them; selected values appear in the chat reasoning panel. Add other reasoning parameters below. Parameter names support dot notation such as thinking.type, which becomes a nested JSON object. Provider reasoning parameters synchronize when this page opens. The switches here control model parameters; the chat reasoning toggle is separate.';

  @override
  String get llmTemperatureHelp =>
      'Controls output randomness; higher values are more creative.';

  @override
  String get llmBooleanValueHelp => 'Boolean parameters do not need a value.';

  @override
  String get reasoningDisableEffort => 'Disable reasoning effort';

  @override
  String get reasoningEnableEffort => 'Enable reasoning effort';

  @override
  String get ocrJsonSizePositive =>
      'Request JSON size must be a positive MiB value.';

  @override
  String get ttsRangeInvalid =>
      'Enter numeric minimum and maximum values for each range; the minimum must not exceed the maximum.';

  @override
  String ttsRangePair(String kind) {
    return 'Enter both the minimum and maximum $kind, or leave both empty.';
  }

  @override
  String get ttsEditTrimTitle => 'Edit custom trim';

  @override
  String ttsVoicesCount(String count) {
    return 'Voices ($count)';
  }

  @override
  String ttsRequestFormatExample(String syntax) {
    return 'Generated in the request format: $syntax';
  }

  @override
  String get mcpServerNameRequired => 'Please enter an MCP server name.';

  @override
  String get mcpStdioCommandRequired => 'stdio mode requires a command.';

  @override
  String get mcpSseUrlRequired => 'SSE mode requires a URL.';

  @override
  String get mcpEditServerTitle => 'Edit MCP server';

  @override
  String get mcpCreateServerTitle => 'New MCP server';

  @override
  String get mcpUnsavedChangesTitle => 'Unsaved changes';

  @override
  String get mcpUnsavedChangesConfirm =>
      'You have unsaved changes. Discard them?';

  @override
  String get mcpTransportType => 'Transport type';

  @override
  String get mcpServerName => 'Server name';

  @override
  String get mcpServerNameHint => 'Enter an MCP server name';

  @override
  String get mcpCommand => 'Command';

  @override
  String get mcpCommandExample => 'Example: npx';

  @override
  String get mcpArguments => 'Arguments';

  @override
  String get mcpArgumentsHint =>
      'Separate arguments with commas, for example: -y, @modelcontextprotocol/server-filesystem, /tmp';

  @override
  String get mcpSseUrlExample => 'Example: http://localhost:3001/sse';

  @override
  String get mcpApiKey => 'API key';

  @override
  String get mcpApiKeyHint => 'Enter an API key (optional)';

  @override
  String get mcpShowKey => 'Show key';

  @override
  String get mcpHideKey => 'Hide key';

  @override
  String get mcpDescriptionHint =>
      'Enter a description for this MCP server (optional)';

  @override
  String get mcpStdioDescription =>
      'stdio starts a local child process as an MCP server and communicates through standard input/output. Recommended for local tools.';

  @override
  String get mcpSseDescription =>
      'SSE connects to a remote MCP server over HTTP SSE. Recommended for remote services.';

  @override
  String get mcpLocalStdio => 'Local (stdio)';

  @override
  String get mcpRemoteSse => 'Remote (SSE)';

  @override
  String get mcpSaving => 'Saving…';

  @override
  String get providerTestSafetyNote =>
      'This test sends a real request to the selected service. MCP only calls the read-only tools/list method; HTTP and web search run one query. Todo reads the list by default; to protect current data, omit the todos parameter or set it to null.';

  @override
  String get providerDeleteConfigTitle => 'Delete configuration';

  @override
  String get providerDeleteConfigConfirm =>
      'Delete this provider configuration and all of its models?';

  @override
  String get providerCreateGroup => 'New group';

  @override
  String get providerEditGroup => 'Edit group';

  @override
  String get providerGroupName => 'Group name';

  @override
  String get providerGroupNameExists =>
      'A group with this name already exists.';

  @override
  String get providerDeleteGroup => 'Delete group';

  @override
  String providerDeleteGroupConfirm(String groupName) {
    return 'Deleting “$groupName” will move its configurations to “Other MCP services”.';
  }

  @override
  String get providerMoveToGroup => 'Move to group';

  @override
  String get providerUnnamed => '(Unnamed)';

  @override
  String get providerHttpSearch => 'HTTP search';

  @override
  String providerHttpToolSubtitle(String url) {
    return 'HTTP tool: $url';
  }

  @override
  String providerLocalStdioSubtitle(String command) {
    return 'Local (stdio): $command';
  }

  @override
  String providerRemoteSseSubtitle(String url) {
    return 'Remote (SSE): $url';
  }

  @override
  String get providerServices => 'Service configurations';

  @override
  String get providerServicesDescription =>
      'Manage remote connections, local stdio, and HTTP search by group';

  @override
  String get providerCreateGroupAction => 'New group';

  @override
  String get providerGroupEmpty =>
      'This group has no configurations. Select “Add” to add an item.';

  @override
  String get providerBuiltinTools => 'Built-in tools';

  @override
  String get providerBuiltinToolsDescription =>
      'Stroom-provided local tool interfaces. Web search is listed in its service group.';

  @override
  String get providerBuiltinToolInterface => 'Built-in tool interface';

  @override
  String get providerViewInterface => 'View interface';

  @override
  String get providerConfigTitle => 'Configuration';

  @override
  String get providerNotFound => 'Provider not found';

  @override
  String get providerConfigurationHeading => 'Provider configuration';

  @override
  String get providerBuiltinWebSearchEmpty =>
      'Built-in web search supports Google, Bing, and Baidu. Its model tool name is web_search.';

  @override
  String get providerNoConfigsAdd =>
      'No provider configurations yet. Select “Add” to create one.';

  @override
  String get providerNoHost => '(Host not set)';

  @override
  String get providerServicesAndTools => 'Services and tools';

  @override
  String get providerManageServicesDescription =>
      'Manage MCP servers, HTTP search, and Stroom built-in tools.';

  @override
  String get providerNoServices => 'No service configurations yet';

  @override
  String get providerAddServiceDescription =>
      'Add an MCP service or HTTP search interface to use it in assistants.';

  @override
  String get providerAddService => 'Add service';

  @override
  String get providerBuiltinBadge => 'Built-in';

  @override
  String get providerBuiltinTtsName => 'TTS (Text to Speech)';

  @override
  String get providerBuiltinLlmName => 'LLM (Large Language Model)';

  @override
  String get providerBuiltinOcrName => 'OCR (Optical Character Recognition)';

  @override
  String get providerBuiltinAsrName => 'STT (Speech to Text)';

  @override
  String get providerBuiltinMcpName => 'MCP (Model Context Protocol)';

  @override
  String get providerBuiltinSearchGroupName => 'Search';

  @override
  String get providerBuiltinMcpServicesGroupName => 'Other MCP Services';

  @override
  String get providerConnectivityTest => 'Connectivity test';

  @override
  String get providerMoveGroupTooltip => 'Move to group';

  @override
  String get providerDeleteTooltip => 'Delete configuration';

  @override
  String providerGroupItemCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '# items',
      one: '# item',
      zero: 'No items',
    );
    return '$_temp0';
  }

  @override
  String get providerGroupActions => 'Group actions';

  @override
  String get providerEditGroupAction => 'Edit group';

  @override
  String get providerDeleteGroupAction => 'Delete group';

  @override
  String get providerAddItem => 'Add item';

  @override
  String get providerMcpMasterLabel => 'MCP servers';

  @override
  String get providerMcpMasterDescription =>
      'Controls whether MCP servers and built-in search tools are available in assistants and chats.';

  @override
  String get providerEnabled => 'Enabled';

  @override
  String get providerDisabled => 'Disabled';

  @override
  String get providerEditSettings => 'Edit provider settings';

  @override
  String get providerModelList => 'Models';

  @override
  String get providerNoModels => 'No models yet';

  @override
  String get providerDeleteModel => 'Delete model';

  @override
  String get providerDeleteModelConfirm =>
      'Are you sure you want to delete this model?';

  @override
  String get providerEditConfig => 'Edit configuration';

  @override
  String providerCreateNamedConfig(String entryName) {
    return 'New $entryName configuration';
  }

  @override
  String get toolHttpSearchType => 'Connection type: HTTP search';

  @override
  String toolInterface(String name) {
    return 'Tool interface: $name';
  }

  @override
  String get toolParameterDefinitions => 'Parameter definitions';

  @override
  String get toolHttpAddress => 'HTTP endpoint URL';

  @override
  String get toolInvalidHttpUrl => 'Enter a valid HTTP or HTTPS URL.';

  @override
  String get toolBuiltinType => 'Connection type: Stroom built-in tool';

  @override
  String get toolBuiltinEnableHelp =>
      'Enable this tool for an assistant in that assistant’s default tool settings.';

  @override
  String get mcpSseUrlLabel => 'SSE URL';

  @override
  String get mcpUrlLabel => 'URL';

  @override
  String providerModelId(String modelId) {
    return 'Model ID: $modelId';
  }

  @override
  String get providerValueNotSet => '(Not set)';

  @override
  String get providerApiKeyInputHint => 'Enter an API key';

  @override
  String get providerSettingsTitle => 'Provider configuration';

  @override
  String get providerBasicInfoTab => 'Basic information';

  @override
  String get providerParameterSettingsTab => 'Parameter settings';

  @override
  String get providerOptionValuesReorderHelp =>
      'Option values (hold the handle to drag and reorder)';

  @override
  String providerOptionIndexLabel(String index) {
    return 'Option $index';
  }

  @override
  String providerOptionExampleHint(String example) {
    return 'e.g. $example';
  }

  @override
  String get providerDeleteOptionTooltip => 'Delete option';

  @override
  String get providerAddOption => 'Add option';

  @override
  String get providerAddCustomParam => 'Add parameter';

  @override
  String get providerNoCustomParams => 'No custom parameters yet';

  @override
  String get providerParamNameLabel => 'Parameter name';

  @override
  String get providerParamDefaultValueLabel => 'Default parameter value';

  @override
  String get providerBooleanParamNoValue =>
      'Boolean parameters do not need a value. The chat panel provides an on/off toggle.';

  @override
  String get providerReasoningParamsHeading => 'Reasoning parameters';

  @override
  String providerReasoningSettingsHelp(
    String parameterName,
    String jsonExample,
  ) {
    return 'The reasoning toggle turns reasoning on or off in chat; you choose its parameter name and on/off values. You can configure one reasoning effort parameter with a required name and optional choices. If you enter only a name, the model configuration can provide the values. Use the buttons below to add other reasoning parameters. Parameter names support dot nesting, for example $parameterName expands to $jsonExample.';
  }

  @override
  String get providerAddReasoningParam => 'Add reasoning parameter';

  @override
  String get providerAddReasoningToggle => 'Add reasoning toggle';

  @override
  String get providerReasoningToggle => 'Reasoning toggle';

  @override
  String get providerDeleteReasoningToggle => 'Delete reasoning toggle';

  @override
  String providerParamNameHint(String examples) {
    return 'e.g. $examples';
  }

  @override
  String get providerReasoningBooleanHelp =>
      'Boolean parameters do not need a value. The chat panel provides an on/off toggle.';

  @override
  String get providerToggleOnValueLabel => 'On value';

  @override
  String get providerToggleOffValueLabel => 'Off value';

  @override
  String providerReasoningToggleSummary(String onValue, String offValue) {
    return 'When reasoning is on, send “$onValue”; when it is off, send “$offValue”.';
  }

  @override
  String get providerAddReasoningEffort => 'Add reasoning effort';

  @override
  String get providerDeleteReasoningEffort =>
      'Delete reasoning effort parameter';

  @override
  String get providerReasoningEffortLockedHint =>
      'Complete the reasoning toggle before configuring reasoning effort.';

  @override
  String get providerJsonValueLabel => 'JSON value';

  @override
  String get providerReasoningOptionsHelp =>
      'Option values (optional; if only the parameter name is entered, the model configuration supplies the value). Hold the handle to drag and reorder.';

  @override
  String get providerParamNameNestedLabel =>
      'Parameter name (supports dot nesting)';

  @override
  String get providerToggleEffortPrerequisite =>
      'Complete the reasoning toggle before configuring reasoning effort.';

  @override
  String get providerToggleRequiredHint =>
      'Complete the reasoning toggle first.';

  @override
  String get providerDeleteCustomParam => 'Delete parameter';

  @override
  String get modelSaveSuccess => 'Model saved';

  @override
  String get modelSaving => 'Saving…';

  @override
  String modelOriginalError(String error) {
    return 'Original error: $error';
  }

  @override
  String get paramTypeStringLabel => 'String';

  @override
  String get paramTypeNumberLabel => 'Number';

  @override
  String get paramTypeBooleanLabel => 'Boolean';

  @override
  String get paramTypeJsonLabel => 'JSON';

  @override
  String ocrConfigUnsupportedParamType(String type) {
    return 'Unsupported type: $type';
  }

  @override
  String ocrConfigUnsupportedParamSaveError(String name, String type) {
    return 'Parameter “$name” uses unsupported type “$type”. Replace it with a supported type or remove the parameter before saving.';
  }

  @override
  String get paramTypeStringHint => 'e.g. cheerful';

  @override
  String get paramTypeNumberHint => 'e.g. 0.8';

  @override
  String get paramTypeBooleanHint => 'e.g. true';

  @override
  String get paramTypeJsonHint => 'e.g. ';

  @override
  String get ankiPageTitle => 'Anki flashcards';

  @override
  String get ankiStatsTooltip => 'Study statistics';

  @override
  String get ankiBrowseCardsTooltip => 'Browse cards';

  @override
  String get ankiStatsTotalCards => 'Total cards';

  @override
  String get ankiStatsNewCards => 'New cards';

  @override
  String get ankiStatsLearning => 'Learning';

  @override
  String get ankiStatsDueForReview => 'Due for review';

  @override
  String get ankiStatsReviewHistory => 'Review history';

  @override
  String get ankiStatsLearningProgress => 'Study progress';

  @override
  String get ankiStatsReviewRate => 'Review rate';

  @override
  String get ankiBrowserSearchHint => 'Search cards...';

  @override
  String get ankiBrowserEmpty => 'No cards';

  @override
  String ankiCardBrowserLoadError(String error) {
    return 'Failed to load cards: $error';
  }

  @override
  String get ankiSyncTooltip => 'AnkiWeb sync';

  @override
  String get ankiNewDeckTooltip => 'New deck';

  @override
  String ankiDeckLoadError(String error) {
    return 'Failed to load decks: $error';
  }

  @override
  String get ankiEmptyDecksTitle => 'No decks yet';

  @override
  String get ankiEmptyDecksDescription => 'Create a deck to start studying';

  @override
  String get ankiNewDeckTitle => 'New deck';

  @override
  String get ankiDeckNameHint => 'Deck name';

  @override
  String get ankiCreateDeck => 'Create';

  @override
  String get ankiRenameDeck => 'Rename deck';

  @override
  String get ankiConfirm => 'OK';

  @override
  String get ankiDeleteDeckTitle => 'Delete deck';

  @override
  String ankiDeleteDeckConfirmation(String deckName) {
    return 'Delete “$deckName” and all its cards?';
  }

  @override
  String get ankiAddCardTitle => 'Add card';

  @override
  String get ankiNoteTypeLabel => 'Note type';

  @override
  String ankiClozeTextHint(String clozeSyntax) {
    return 'Text (mark deletions with $clozeSyntax)';
  }

  @override
  String get ankiFrontQuestionHint => 'Front (question)';

  @override
  String get ankiBackExtraLabel => 'Back / extra';

  @override
  String get ankiTagsLabel => 'Tags (separated by spaces)';

  @override
  String get ankiTagsHint => 'Example: math physics';

  @override
  String get ankiAdd => 'Add';

  @override
  String get ankiStatNew => 'New';

  @override
  String get ankiStatLearning => 'Learning';

  @override
  String get ankiStatReview => 'Review';

  @override
  String get ankiAddCardAction => 'Add card';

  @override
  String get ankiRenameAction => 'Rename';

  @override
  String get ankiDeleteAction => 'Delete';

  @override
  String get ankiNoCardContent => 'No card content';

  @override
  String get ankiStudy => 'Study';

  @override
  String get ankiWhiteboardTooltip => 'Whiteboard';

  @override
  String get ankiFrontLabel => 'Front';

  @override
  String get ankiBackLabel => 'Back';

  @override
  String get ankiShowAnswer => 'Show answer';

  @override
  String get ankiRatingAgain => 'Again';

  @override
  String get ankiRatingHard => 'Hard';

  @override
  String get ankiRatingGood => 'Good';

  @override
  String get ankiRatingEasy => 'Easy';

  @override
  String get ankiNoCardsToStudy => 'No cards to study right now';

  @override
  String get ankiNoCardsHint => 'Add new cards or come back later';

  @override
  String get ankiBack => 'Back';

  @override
  String get ankiSyncPageTitle => 'Anki sync';

  @override
  String get ankiSyncChooseMode => 'Choose a sync mode';

  @override
  String get ankiSyncModeHelp =>
      'Login status is stored separately for each service. Switching modes does not merge or overwrite data.';

  @override
  String get ankiSyncSelfHostedMode => 'Self-hosted server';

  @override
  String get ankiSyncServerAddress => 'Server address';

  @override
  String get ankiSyncServerHelp =>
      'Remote self-hosted servers must use HTTPS; HTTP is allowed for local addresses. The server must support Anki sync v10, and certificate verification is enabled by default.';

  @override
  String get ankiSyncCustomCaTitle => 'Custom CA certificate (optional)';

  @override
  String get ankiSyncCustomCaHelp =>
      'Only enter this when the server uses a self-signed certificate';

  @override
  String get ankiSyncOfficialHelp =>
      'Use the official AnkiWeb sync service. Your password is sent only when logging in and is not stored in Stroom.';

  @override
  String ankiSyncConnected(String service) {
    return 'Connected to $service';
  }

  @override
  String ankiSyncNotConnected(String service) {
    return 'Not connected to $service';
  }

  @override
  String ankiSyncLoginForService(String service) {
    return 'Log in to $service';
  }

  @override
  String get ankiSyncCheckServerStatus => 'Check server status';

  @override
  String get ankiSyncLogout => 'Log out';

  @override
  String get ankiSyncBothWays => 'Two-way sync';

  @override
  String get ankiSyncOverwriteServer => 'Replace server data with local data';

  @override
  String get ankiSyncReplaceLocal => 'Replace local data with server data';

  @override
  String get ankiSyncHelp =>
      'Two-way sync merges incremental collection changes and transfers media files. If the schema version differs, choose a full upload or download. A failed full download will try to restore the original collection and media directory.';

  @override
  String get ankiSyncStatusRestored =>
      'Restored the securely saved login session';

  @override
  String get ankiSyncStatusReadSavedSessionFailed =>
      'Could not read the saved login session. Please log in again.';

  @override
  String get ankiSyncInvalidServerUrl =>
      'Server address must be an HTTPS URL. HTTP is allowed only for a local loopback address. User information and query parameters are not allowed.';

  @override
  String ankiSyncStatusSettingsNotSaved(String error) {
    return 'Settings not saved: $error';
  }

  @override
  String get ankiSyncStatusServerAddressChanged =>
      'Server address changed. Please log in again to continue.';

  @override
  String get ankiSyncStatusVerifyingLogin => 'Verifying login…';

  @override
  String get ankiSyncStatusLoginSuccess =>
      'Login successful. Your password was not saved; the sync key was encrypted and saved.';

  @override
  String get ankiSyncLoginSuccessPromptTitle => 'Login successful';

  @override
  String get ankiSyncLoginSuccessPromptMessage =>
      'Would you like to sync your collection now?';

  @override
  String get ankiSyncLoginSuccessPromptSync => 'Sync now';

  @override
  String get ankiSyncLoginSuccessPromptLater => 'Continue';

  @override
  String get ankiSyncStatusLoginSuccessNoSave =>
      'Login successful, but the sync key could not be stored securely. You will need to log in again after closing this page.';

  @override
  String ankiSyncStatusLoginFailed(String error) {
    return 'Login failed: $error';
  }

  @override
  String get ankiSyncLoginAnkiWeb => 'Log in to AnkiWeb';

  @override
  String get ankiSyncLoginSelfHosted => 'Log in to self-hosted server';

  @override
  String get ankiSyncEmailOrUsername => 'Email / username';

  @override
  String get ankiSyncEmailOrUsernameRequired => 'Enter an email or username';

  @override
  String get ankiSyncPassword => 'Password';

  @override
  String get ankiSyncPasswordRequired => 'Enter a password';

  @override
  String get ankiSyncLogin => 'Log in';

  @override
  String get ankiSyncStatusPreparingServerSettings =>
      'Preparing server settings…';

  @override
  String get ankiSyncStatusReadingCollection =>
      'Reading server collection status…';

  @override
  String get ankiSyncStatusConnectedCollectionEmpty =>
      'Connected. The server collection is empty.';

  @override
  String get ankiSyncStatusConnectedStatusRead =>
      'Connected. Server status was read.';

  @override
  String get ankiSyncStatusUpgradeClient =>
      'This server requires a newer sync client.';

  @override
  String ankiSyncStatusCheckFailed(String error) {
    return 'Status check failed: $error';
  }

  @override
  String get ankiSyncStatusPreparingUpload => 'Preparing upload settings…';

  @override
  String get ankiSyncOverwriteServerConfirmTitle =>
      'Replace the server collection with the local one?';

  @override
  String get ankiSyncOverwriteServerConfirmMessage =>
      'The server collection will be fully replaced with local data. Stroom will first keep a backup of the local database.\n\nMedia files will still be synchronized in both directions according to the server media list.';

  @override
  String get ankiSyncOverwriteServerAction => 'Replace server collection';

  @override
  String get ankiSyncStatusBackingUpUploading =>
      'Backing up and uploading collection…';

  @override
  String ankiSyncStatusUploadComplete(
    int uploaded,
    int downloaded,
    int deleted,
    String backup,
  ) {
    return 'The server accepted the local collection. Media sync completed: uploaded $uploaded files, downloaded $downloaded, deleted $deleted.$backup Please check server status again.';
  }

  @override
  String ankiSyncStatusBackupPath(String path) {
    return '\nLocal backup: $path';
  }

  @override
  String get ankiSyncStatusMediaSyncIncomplete =>
      'The server collection was replaced, but media sync did not finish: ';

  @override
  String get ankiSyncStatusUploadFailed => 'Upload failed: ';

  @override
  String get ankiSyncStatusPreparingDownload => 'Preparing download settings…';

  @override
  String get ankiSyncReplaceLocalConfirmTitle =>
      'Replace the local collection with the server one?';

  @override
  String get ankiSyncReplaceLocalConfirmMessage =>
      'The local collection will be replaced with server data. Stroom will first keep a backup of the local database.\n\nServer media will replace local media and missing files will be downloaded. If any step fails or the app exits in the middle, Stroom will restore the local collection and media before opening the decks next time.';

  @override
  String get ankiSyncReplaceLocalAction => 'Replace local data';

  @override
  String get ankiSyncStatusDownloadingValidating =>
      'Downloading and validating collection…';

  @override
  String ankiSyncStatusDownloadComplete(
    int downloaded,
    int uploaded,
    int deleted,
    String backup,
  ) {
    return 'The local collection was replaced and passed the SQLite check. Media sync completed: downloaded $downloaded files, uploaded $uploaded, deleted $deleted.$backup Please check server status again.';
  }

  @override
  String ankiSyncStatusDownloadFailed(String error) {
    return 'Download failed: $error';
  }

  @override
  String get ankiSyncStatusPreparingSync => 'Preparing sync…';

  @override
  String get ankiSyncStatusMergingChanges => 'Merging collection changes…';

  @override
  String get ankiSyncStatusMergeCompleteSyncMedia =>
      'Collection changes merged. Syncing media files…';

  @override
  String ankiSyncStatusChangedNotes(int notes, int cards, int reviews) {
    return '$notes notes, $cards cards, and $reviews review records added or updated';
  }

  @override
  String get ankiSyncStatusNoCollectionChanges =>
      'No collection changes to merge';

  @override
  String ankiSyncStatusTwoWayComplete(
    String collection,
    int uploaded,
    int downloaded,
    int deleted,
  ) {
    return 'Two-way sync complete: $collection; media uploaded $uploaded, downloaded $downloaded, deleted $deleted.';
  }

  @override
  String get ankiSyncStatusCollectionMergedMediaIncomplete =>
      'Collection changes were merged, but media sync did not finish: ';

  @override
  String get ankiSyncStatusSyncIncomplete => 'Sync did not finish: ';

  @override
  String get ankiSyncStatusClearingLogin => 'Clearing login session…';

  @override
  String get ankiSyncStatusLoggedOut =>
      'Logged out. The sync key was deleted from secure storage.';

  @override
  String get ankiSyncStatusClearLoginFailed =>
      'Could not clear the saved login session';

  @override
  String get ankiSyncStatusOperationIncomplete =>
      'Operation did not finish. Check secure storage, network, and server address.';

  @override
  String get ankiSyncUnknown => 'Unknown';

  @override
  String get ankiSyncServerCollectionEmpty => 'Server collection is empty';

  @override
  String get ankiSyncServerCollectionAvailable =>
      'Server collection is available';

  @override
  String ankiSyncSchemaStatus(int schema, int usn, String modified) {
    return 'Schema version $schema · USN $usn · Modified $modified';
  }

  @override
  String get asrSettingsTooltip => 'Settings';

  @override
  String get asrClearTooltip => 'Clear selected audio';

  @override
  String get asrClearTitle => 'Clear selected audio?';

  @override
  String get asrClearDescription =>
      'This removes the selected audio from this task. Original files are kept.';

  @override
  String get asrLongPressToReorder => 'Long press to reorder';

  @override
  String get asrCompressionFollowProvider => 'Follow provider';

  @override
  String get asrCompressionTooltip => 'Compression for this task';

  @override
  String get asrPageTitle => 'Audio Transcription';

  @override
  String get clear => 'Clear';

  @override
  String get configure => 'Configure';

  @override
  String get asrModel => 'Recognition model';

  @override
  String get reselectModel => 'Please select a model again';

  @override
  String get selectAsrModel => 'Select a recognition model';

  @override
  String get enterPublicAudioUrl => 'Enter a public audio URL';

  @override
  String get recordingSelection => 'Recordings';

  @override
  String get audioFiles => 'Audio files';

  @override
  String get noAudioSelected => 'No audio files selected';

  @override
  String get supportedAudioFormats =>
      'Supports common audio formats such as WAV, MP3, M4A, and OGG';

  @override
  String asrSelectedAudioCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count audio files selected',
      one: '$count audio file selected',
      zero: 'No audio files selected',
    );
    return '$_temp0';
  }

  @override
  String asrSelectedAudioCountShort(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count audio files selected',
      one: '$count audio file selected',
    );
    return '$_temp0';
  }

  @override
  String get asrReselect => 'Select again';

  @override
  String get asrUrlLabel => 'URL | Public link';

  @override
  String get asrErrorDetails => 'View error details';

  @override
  String get asrResultSaved => 'Transcription result saved';

  @override
  String get asrWorking => 'Transcribing…';

  @override
  String get asrStart => 'Start transcription';

  @override
  String get saveTo => 'Save to';

  @override
  String get rootFolder => 'Root folder';

  @override
  String get chooseSaveFolder => 'Choose a folder';

  @override
  String get linkAlreadyAdded => 'This link is already in the list';

  @override
  String get chooseAudioSource => 'Choose an audio source';

  @override
  String get inAppRecordings => 'In-app recordings';

  @override
  String get chooseGeneratedRecordings => 'Choose from generated recordings';

  @override
  String get systemAudioFiles => 'System audio files';

  @override
  String get chooseDeviceAudioFiles => 'Choose files from your device';

  @override
  String get cannotReadAudioFile => 'Could not read the audio file';

  @override
  String chooseAudioFileFailed(String details) {
    return 'Could not select audio file: $details';
  }

  @override
  String get chooseInAppRecording => 'Choose in-app recordings';

  @override
  String get noRecordings => 'No recordings';

  @override
  String durationSeconds(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '$seconds secs',
      one: '$seconds sec',
    );
    return '$_temp0';
  }

  @override
  String get asrNeedsProvider =>
      'Configure an audio transcription provider and model in Settings first';

  @override
  String get asrModelUnavailable =>
      'The original recognition model is unavailable or cannot be verified. Please select a model again.';

  @override
  String get asrUrlProviderRemoveFiles =>
      'This provider uploads audio by URL. Remove local audio files and try again.';

  @override
  String get asrFileProviderRemoveUrls =>
      'This provider uploads audio files and does not support transcription by link. Remove links and try again.';

  @override
  String asrTaskStartFailed(String details) {
    return 'Could not start the task: $details';
  }

  @override
  String get asrInvalidUrl =>
      'Invalid URL. It must start with http:// or https://';

  @override
  String get asrEnterAudioUrl => 'Enter an audio URL';

  @override
  String get asrUrlProviderHelp =>
      'This provider uploads audio by URL. Enter a public audio URL (http/https).';

  @override
  String get cancel => 'Cancel';

  @override
  String get add => 'Add';

  @override
  String get ttsPageTitle => 'Audio';

  @override
  String ttsAudioImportedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count audio files imported',
      one: '$count audio file imported',
    );
    return '$_temp0';
  }

  @override
  String ttsImportFailed(String details) {
    return 'Import failed: $details';
  }

  @override
  String get ttsFileReadFailed => 'Could not read file data';

  @override
  String get ttsExportAudioFile => 'Export audio file';

  @override
  String ttsExportedTo(String path) {
    return 'Exported to: $path';
  }

  @override
  String ttsExportFailed(String details) {
    return 'Export failed: $details';
  }

  @override
  String get ttsConfirmRegenerate => 'Confirm regeneration';

  @override
  String ttsRegenerateConfirmFile(String fileName) {
    return 'Regenerate audio “$fileName”?';
  }

  @override
  String get ttsRegenerateOverwrite =>
      'The original audio file will be replaced after regeneration.';

  @override
  String get ttsRegenerate => 'Regenerate audio';

  @override
  String ttsCopiedFailed(String details) {
    return 'Could not copy: $details';
  }

  @override
  String get ttsChooseExportFolder => 'Choose export folder';

  @override
  String get ttsExportAudio => 'Export audio';

  @override
  String ttsExportedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files exported',
      one: '$count file exported',
    );
    return '$_temp0';
  }

  @override
  String get ttsFolderExport => 'Export folder';

  @override
  String get ttsWebFolderExportHelp =>
      'Your browser cannot choose an export folder. A ZIP file will be downloaded with the folder structure preserved.';

  @override
  String get ttsDownloadZip => 'Download ZIP file';

  @override
  String get ttsExportAudioFolder => 'Export audio folder';

  @override
  String get ttsRecord => 'Record';

  @override
  String get ttsImport => 'Import';

  @override
  String get ttsPlay => 'Play';

  @override
  String get ttsExportLocal => 'Export to device';

  @override
  String get ttsRegenerateQuestion => 'Regenerate';

  @override
  String get ttsNeedsProvider =>
      'Configure a speech synthesis provider and model in Settings first';

  @override
  String get ttsAddedToTasks =>
      'Added to the task list. Generating in the background…';

  @override
  String get ttsCreateTitle => 'Speech Synthesis';

  @override
  String get ttsOriginalTitle => 'Recording title';

  @override
  String get ttsUseOriginalTitle => 'Use original title';

  @override
  String get ttsAudioFileNameHint => 'Saved audio file name (optional)';

  @override
  String get ttsTextToConvert => 'Text to convert';

  @override
  String get ttsSpeechContent => 'Speech content';

  @override
  String get ttsTextHint => 'Enter text to convert to speech…';

  @override
  String get ttsFullscreenEdit => 'Edit in full screen';

  @override
  String ttsTextLimitWarning(int limit) {
    return 'Text exceeds the limit (maximum $limit characters)';
  }

  @override
  String get ttsImportText => 'Import text';

  @override
  String get ttsPaste => 'Paste text';

  @override
  String get ttsImportTextFiles => 'Import TXT or Markdown files';

  @override
  String get ttsClipboardEmpty => 'The clipboard has no text.';

  @override
  String ttsTextImportFailed(String details) {
    return 'Text import failed: $details';
  }

  @override
  String get ttsLongPressToSort => 'Long press to drag and reorder';

  @override
  String get ttsReplaceText => 'Replace text';

  @override
  String get ttsAppendText => 'Append to end';

  @override
  String get ttsReplaceTextConfirm =>
      'Replace the current conversion text with the imported files?';

  @override
  String get ttsClearDraft => 'Clear draft';

  @override
  String get ttsClearDraftConfirm =>
      'This clears the title, conversion text, voice instructions, and custom parameter values. It does not delete saved audio files.';

  @override
  String get ttsRemoveImportedFile => 'Remove file';

  @override
  String get ttsKeepCurrentText => 'Keep current text';

  @override
  String get ttsReplaceAfterPicking =>
      'Confirm replacement after choosing files';

  @override
  String get ttsImportTextDescription => 'Choose one or more text files';

  @override
  String get ttsPasteTextDescription => 'Append clipboard text to the end';

  @override
  String get ttsTextImportUnsupportedFile =>
      'Unsupported file type. Choose a TXT or Markdown file.';

  @override
  String get ttsTextImportEmpty => 'The text file is empty.';

  @override
  String get ttsTextImportInvalidEncoding => 'The file is not valid UTF-8.';

  @override
  String get ttsTextImportTooLarge =>
      'The file or selection exceeds the 10 MB limit.';

  @override
  String get ttsTextImportReadError =>
      'Could not read the file. Try choosing it again.';

  @override
  String get ttsSynthesisConfig => 'Synthesis settings';

  @override
  String get ttsVoiceAndSoundHelp => 'Adjust the voice and sound';

  @override
  String get ttsProviderSettingsLead => 'in ';

  @override
  String get ttsProviderSettings => 'TTS provider settings';

  @override
  String get ttsProviderSettingsTail => ' to configure more parameters';

  @override
  String get ttsEditText => 'Edit text';

  @override
  String get ttsClose => 'Close';

  @override
  String get ttsVoice => 'Voice';

  @override
  String get ttsSelectVoice => 'Select a voice';

  @override
  String get ttsSpeed => 'Speed';

  @override
  String get ttsNormal => 'Normal';

  @override
  String get ttsVolume => 'Volume';

  @override
  String get ttsInstruction => 'Speaking style instruction';

  @override
  String get ttsInstructionHint =>
      'For example: Speak in a cheerful and excited tone';

  @override
  String get ttsCustomParams => 'Custom parameters';

  @override
  String ttsDefaultValue(Object value) {
    return 'Default: $value';
  }

  @override
  String get ttsGenerateRecording => 'Generate recording';

  @override
  String ttsSaveAs(String path, String name, String format) {
    return 'Save as: $path/$name.$format';
  }

  @override
  String get ttsChooseSaveFolder => 'Choose a folder';

  @override
  String get ttsFillTextError => 'Enter text to convert';

  @override
  String get voiceBatchTitle => 'Add voices in bulk';

  @override
  String get voiceBatchConfirm => 'Add selected voices';

  @override
  String get voiceBatchSeparator => 'Separator:';

  @override
  String get voiceBatchCustomSeparatorHint => 'Enter a custom separator';

  @override
  String get voiceBatchFieldOrder => 'Field order:';

  @override
  String get voiceBatchNameThenId => '1st = name, 2nd = ID';

  @override
  String get voiceBatchIdThenName => '1st = ID, 2nd = name';

  @override
  String voiceBatchColumnChoice(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Detected $count columns. Choose the starting column for the name/ID:',
      one:
          'Detected $count column. Choose the starting column for the name/ID:',
    );
    return '$_temp0';
  }

  @override
  String voiceBatchColumn(int index, String sample) {
    return 'Column $index: $sample';
  }

  @override
  String get voiceBatchSingleColumn =>
      'One column detected. All values will be used as IDs (name = ID).';

  @override
  String get voiceBatchInputHint =>
      'Separate name and ID with Tab, commas, semicolons, or vertical bars (one pair per line)';

  @override
  String get voiceBatchNoPreview => 'Nothing to preview';

  @override
  String get voiceName => 'Voice name';

  @override
  String get voiceId => 'Voice ID';

  @override
  String get status => 'Status';

  @override
  String get voiceNew => '✅ New';

  @override
  String get voiceIdExists => '⚠️ ID already exists';

  @override
  String voiceFormatError(String details) {
    return '❌ Format error$details';
  }

  @override
  String voiceDuplicateIds(int count, String ids) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count duplicate IDs found: $ids',
      one: '$count duplicate ID found: $ids',
    );
    return '$_temp0';
  }

  @override
  String get voiceInsufficientColumnData =>
      'Not enough data in the selected columns';

  @override
  String get voiceCustomSeparator => 'Custom…';

  @override
  String get voiceCommaSeparator => 'Comma (,)';

  @override
  String get voiceSemicolonSeparator => 'Semicolon (;)';

  @override
  String get voicePipeSeparator => 'Vertical bar (|)';

  @override
  String get voiceTabSeparator => 'Tab';

  @override
  String get voiceEditorTitle => 'Edit voices';

  @override
  String get save => 'Save';

  @override
  String get voiceAddRow => 'Add row';

  @override
  String get voiceBatchAdd => 'Add in bulk';

  @override
  String get voiceNoneAdd => 'No voices yet. Add one to get started.';

  @override
  String get delete => 'Delete';

  @override
  String get voiceDuplicateResolution =>
      'The following voice IDs are duplicated. Choose how to handle each one:';

  @override
  String get update => 'Update';

  @override
  String get skip => 'Skip';

  @override
  String voiceDuplicatesRemaining(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count duplicates remain',
      one: '$count duplicate remains',
    );
    return '$_temp0';
  }

  @override
  String get continueEditing => 'Continue editing';

  @override
  String get asrRetryIncomplete =>
      'Retry audio is incomplete. Clear the list and select all audio again.';

  @override
  String asrRetryAudioUnreadable(String details) {
    return 'Retry audio data could not be read. Select the audio again: $details';
  }

  @override
  String get asrLegacyRetryUnavailable =>
      'Legacy retry audio is unavailable. Select the audio again.';

  @override
  String get asrRetryDataUnreadable =>
      'Retry data could not be read. Select the audio again.';

  @override
  String get ttsSynthesisModel => 'Synthesis model';

  @override
  String get asrRetryUnavailable =>
      'Retry audio is unavailable. Select the audio again.';

  @override
  String get chatRequest => 'Request';

  @override
  String get chatResponse => 'Response';

  @override
  String get chatNoErrorDetails => 'No details available';

  @override
  String get ttsInstructionDescription =>
      'Describe tone, emotion, speed, accent, and other qualities in natural language. The model adjusts the synthesized voice accordingly.';

  @override
  String get audioPlayerSourceTextSource => 'Choose source text';

  @override
  String get audioPlayerChooseInAppText => 'Choose in app text';

  @override
  String get audioPlayerChooseSavedTextSubtitle =>
      'Choose a saved text file from the app';

  @override
  String get audioPlayerChooseSystemText => 'Choose system text file';

  @override
  String get audioPlayerChooseDeviceTextSubtitle =>
      'Choose a text file from device storage';

  @override
  String get audioPlayerSelectInAppText => 'Choose in app text';

  @override
  String get audioPlayerNoTextFiles => 'No text files yet';

  @override
  String audioPlayerCharacterCount(int count) {
    return '$count characters';
  }

  @override
  String audioPlayerSelectTextFailure(String error) {
    return 'Failed to select text: $error';
  }

  @override
  String get audioPlayerCannotReadTextFile => 'Unable to read text file';

  @override
  String audioPlayerUploadTextFailure(String error) {
    return 'Failed to upload source text: $error';
  }

  @override
  String get audioPlayerTextContentEmpty => 'Text is empty';

  @override
  String audioPlayerSaveTextFailure(String error) {
    return 'Failed to save source text: $error';
  }

  @override
  String get audioPlayerSourceTextUploaded => 'Source text uploaded';

  @override
  String get audioPlayerSourceTextUpdated => 'Source text updated';

  @override
  String get audioPlayerConfigureTtsProvider =>
      'Configure a TTS provider first';

  @override
  String get audioPlayerNoStreamingModels =>
      'No model supports streaming playback';

  @override
  String get audioPlayerSelectStreamingModel =>
      'Select a streaming playback model';

  @override
  String get audioPlayerProviderFallback => 'Provider';

  @override
  String audioPlayerStartStreaming(String model) {
    return 'Starting streaming playback: $model';
  }

  @override
  String audioPlayerFileNotFound(String path) {
    return 'Audio file not found: $path';
  }

  @override
  String get audioPlayerUnableToLoadAudio => 'Unable to load audio data';

  @override
  String get audioPlayerSourceText => 'Source text';

  @override
  String get audioPlayerNoSourceText => '(No source text)';

  @override
  String get audioPlayerUploadSourceText => 'Upload source text';

  @override
  String get audioPlayerEditSourceText => 'Edit source text';

  @override
  String get audioPlayerCompanionTextMissing => 'No companion text file found';

  @override
  String get audioPlayerPlaySelection => 'Play selection';

  @override
  String get audioPlayerGenerateSelection => 'Generate selection';

  @override
  String get audioPlayerPlaying => 'Playing...';

  @override
  String get audioPlayerPaused => 'Paused';

  @override
  String get audioPlayerPlaybackSpeed => 'Playback speed';

  @override
  String get audioPlayerFailed => 'Playback failed';

  @override
  String get audioPlayerRetry => 'Retry';

  @override
  String get audioPlayerLoading => 'Loading audio...';

  @override
  String get audioPlayerClose => 'Close';

  @override
  String get audioRecordingBrowserUnsupportedShort =>
      'Recording is not supported in the browser. Use the app version.';

  @override
  String get audioRecordingMicrophonePermissionRequired =>
      'Microphone permission is required to record';

  @override
  String audioRecordingStartFailure(String error) {
    return 'Failed to start recording: $error';
  }

  @override
  String audioRecordingPauseFailure(String error) {
    return 'Failed to pause recording: $error';
  }

  @override
  String audioRecordingResumeFailure(String error) {
    return 'Failed to resume recording: $error';
  }

  @override
  String get audioRecordingInvalidFile =>
      'Recording file is invalid. Record again.';

  @override
  String audioRecordingStopFailure(String error) {
    return 'Failed to stop recording: $error';
  }

  @override
  String get audioRecordingFileNotFound => 'Recording file not found';

  @override
  String get audioRecordingFileEmpty => 'Recording file is empty';

  @override
  String audioRecordingSaved(String name) {
    return 'Recording saved: $name';
  }

  @override
  String audioRecordingSaveFailure(String error) {
    return 'Failed to save recording: $error';
  }

  @override
  String get audioRecordingTitle => 'Recording';

  @override
  String get audioRecordingBrowserUnsupported =>
      'Recording is not supported in the browser';

  @override
  String get audioRecordingUseApp => 'Use the app version to record';

  @override
  String get audioRecordingDraftRecoveryHint =>
      'An unsaved recording draft was found. You can save it to the audio library.';

  @override
  String get audioRecordingRecording => 'Recording ●';

  @override
  String get audioRecordingPaused => 'Paused ||';

  @override
  String get audioRecordingPreparing => 'Preparing...';

  @override
  String get audioRecordingStart => 'Start recording';

  @override
  String get audioRecordingPause => 'Pause';

  @override
  String get audioRecordingStopping => 'Stopping...';

  @override
  String get audioRecordingStop => 'Stop';

  @override
  String get audioRecordingResume => 'Resume';

  @override
  String get audioRecordingSaving => 'Saving...';

  @override
  String get audioRecordingSave => 'Save recording';

  @override
  String get audioRecordingRecordAgain => 'Record again';

  @override
  String get audioRecordingWaveformPaused =>
      'Recording paused; waveform is frozen';

  @override
  String get audioRecordingWaveformLive => 'Live audio waveform';

  @override
  String get audioSeparationTitle => 'Video audio separation';

  @override
  String get audioSeparationChooseVideoSource => 'Choose video source';

  @override
  String get audioSeparationChooseAppAlbum => 'Choose from app library';

  @override
  String get audioSeparationChooseSavedVideoSubtitle =>
      'Choose a saved video from the app';

  @override
  String get audioSeparationChooseSystemAlbum => 'Choose from system storage';

  @override
  String get audioSeparationChooseDeviceVideoSubtitle =>
      'Choose a video file from device storage';

  @override
  String audioSeparationChooseVideoFailure(String error) {
    return 'Failed to choose video: $error';
  }

  @override
  String get audioSeparationTaskFailurePrefix => 'Audio extraction failed: ';

  @override
  String get audioSeparationEngineMissing =>
      'Audio separation engine not detected';

  @override
  String get audioSeparationEngineMissingHelp =>
      'Restart the app or check that its resources are complete.';

  @override
  String get audioSeparationNoVideoSelected => 'No video selected';

  @override
  String get audioSeparationSupportedFormatsHint =>
      'Supported formats: mp4, mov, m4v, 3gp';

  @override
  String get audioSeparationSuccess =>
      'Audio extracted and saved to the audio library';

  @override
  String get audioSeparationView => 'View';

  @override
  String audioSeparationSelectedVideoCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Selected $count videos',
      one: 'Selected $count video',
    );
    return '$_temp0';
  }

  @override
  String get audioSeparationExtracting => 'Extracting...';

  @override
  String get audioSeparationExtractAudio => 'Extract audio';

  @override
  String get audioSeparationSaveTo => 'Save to';

  @override
  String get audioSeparationChooseSaveFolder => 'Choose save folder';

  @override
  String get audioSeparationCannotReadVideoFile => 'Unable to read video file';

  @override
  String audioSeparationChooseVideoFileFailure(String error) {
    return 'Failed to select video file: $error';
  }

  @override
  String get audioSeparationUnknownFormat => 'Unknown';

  @override
  String audioSeparationUnsupportedFormats(String formats) {
    return 'Unsupported formats: $formats. Supported formats: MP4, MOV, M4V, 3GP.';
  }

  @override
  String get audioSeparationEngineUnavailable =>
      'Audio separation engine is unavailable.';

  @override
  String get backgroundOptimizationTitle => 'Background Optimization';

  @override
  String get backgroundOptimizationEnvironment => 'System Environment';

  @override
  String get backgroundOptimizationChecks => 'Background Service Status';

  @override
  String get backgroundOptimizationKeepAliveStrategies =>
      'Keep-Alive Strategies';

  @override
  String get backgroundOptimizationDetecting => 'Checking…';

  @override
  String get backgroundOptimizationUnsupportedStatus =>
      'Background services are not supported on this platform';

  @override
  String get backgroundOptimizationServiceRunning =>
      'Background service is running';

  @override
  String get backgroundOptimizationServiceStopped =>
      'Background service is not running';

  @override
  String get backgroundOptimizationServiceCheckFailed =>
      'Could not check background service status';

  @override
  String get backgroundOptimizationDesktopTrayUnavailable =>
      'The desktop tray is unavailable. Closing the window will exit the app.';

  @override
  String get backgroundOptimizationDesktopCloseExits =>
      'The app exits when the desktop window closes';

  @override
  String get backgroundOptimizationDesktopTrayKeepsAlive =>
      'The desktop tray keeps the app running';

  @override
  String get backgroundOptimizationStartFailed => 'Could not start the service';

  @override
  String get backgroundOptimizationStopFailed => 'Could not stop the service';

  @override
  String get backgroundOptimizationRestartFailed =>
      'Could not restart the service';

  @override
  String get backgroundOptimizationStopService => 'Stop Service';

  @override
  String get backgroundOptimizationRestartService => 'Restart Service';

  @override
  String get backgroundOptimizationStartService => 'Start Service';

  @override
  String get backgroundOptimizationRedetect => 'Check Again';

  @override
  String get backgroundOptimizationUnsupportedControl =>
      'Background service controls are not supported on this platform.';

  @override
  String get backgroundOptimizationCheckingBattery =>
      'Checking battery optimization status…';

  @override
  String get backgroundOptimizationBatteryIgnored =>
      'Battery optimization is disabled for this app';

  @override
  String get backgroundOptimizationBatteryMayKill =>
      'Battery optimization is enabled — background activity may be stopped';

  @override
  String get backgroundOptimizationIgnoreBattery =>
      'Disable Battery Optimization';

  @override
  String get backgroundOptimizationExactAlarm =>
      'Allow Exact Alarms (more reliable background activity)';

  @override
  String get backgroundOptimizationWatchdogTitle => 'AlarmManager Watchdog';

  @override
  String get backgroundOptimizationWatchdogDetail =>
      'When enabled, Android checks the background service every 5 minutes using a native alarm. If the system kills the process, the alarm restarts it.\n\nThe alarm still works while the device is in Doze mode and is rescheduled after a reboot.\n\nRecommended for users who rely heavily on background tasks.\nBattery impact: very low; the device wakes briefly for each check.';

  @override
  String get backgroundOptimizationSaveWatchdogFailed =>
      'Could not save the watchdog setting; it was not changed';

  @override
  String get backgroundOptimizationWatchdogActivationFailed =>
      'Could not activate the watchdog; background service status is unconfirmed';

  @override
  String get backgroundOptimizationColdStartTitle =>
      'Restore Service on App Launch';

  @override
  String get backgroundOptimizationColdStartDetail =>
      'When enabled, the app checks for and restores a previously running background service each time it opens.\n\nIf the system or user stops the app process, the background service restarts the next time you open the app.\n\nRecommended for all users.\nBattery impact: none; the app checks only once at launch.';

  @override
  String get backgroundOptimizationSaveColdStartFailed =>
      'Could not save the launch recovery setting; it was not changed';

  @override
  String get backgroundOptimizationBatteryReminderTitle =>
      'Battery Optimization Reminder';

  @override
  String get backgroundOptimizationBatteryReminderDetail =>
      'When enabled, this page shows the battery optimization status. If the app is not on the battery exemption list, you can open system settings to exempt it.\n\nAndroid battery optimization (Doze) limits background apps. Adding this app to the exemption list prevents the system from stopping it to save power.\n\nTurning this off only hides the reminder card; it does not change the app’s battery exemption.';

  @override
  String get backgroundOptimizationStrategyIntro =>
      'These strategies can be enabled independently. They are all on by default for the most reliable background activity. Turning one off affects only that strategy, not the background service itself.';

  @override
  String get backgroundOptimizationIosNoteTitle => 'iOS Background Tasks';

  @override
  String get backgroundOptimizationIosSupported =>
      'This version of iOS (26 or later) supports ongoing background tasks. Tasks usually continue when you switch apps or lock the screen, though the system may stop them when resources are low. You can view progress on the Lock Screen.';

  @override
  String get backgroundOptimizationIosUnsupported =>
      'This app build does not yet provide ongoing background tasks. While a task is running, return to the app every few minutes (about every 5–10 minutes; timing depends on iOS) to refresh its background time and prevent suspension.';

  @override
  String get backgroundOptimizationIosWarning =>
      'On every iOS version, do not swipe Stroom away in the app switcher. Doing so immediately stops all running tasks.';

  @override
  String get backgroundOptimizationDesktopIntro =>
      'Desktop systems do not have the mobile platforms’ process keep-alive mechanism, but the app can continue running after its window closes.';

  @override
  String get backgroundOptimizationCloseMinimizeTitle =>
      'Minimize on Window Close';

  @override
  String get backgroundOptimizationCloseMinimizeDetail =>
      'When enabled, clicking the window’s close button hides the app in the system tray instead of exiting. Background tasks continue running.\n\nRestore the window from the tray icon or its “Show Main Window” menu item. To exit, use the “Quit App” button below.\n\nRecommended for all desktop users.';

  @override
  String get backgroundOptimizationQuitApp => 'Quit App';

  @override
  String get backgroundOptimizationGotIt => 'Got it';

  @override
  String get backgroundOptimizationWebNoteTitle => 'Web Background Tasks';

  @override
  String get backgroundOptimizationWebNote =>
      'Browsers cannot keep apps running in the background. Closing or refreshing this tab, or the browser freezing an inactive background tab, immediately stops running tasks. Keep the Stroom tab open and in the foreground while tasks run.';

  @override
  String get backgroundOptimizationTutorial => 'Platform Guides';

  @override
  String get backgroundOptimizationTutorialDescription =>
      'View background optimization guides for each platform';

  @override
  String get backgroundOptimizationServiceCheckingDescription =>
      'Checking background service status…';

  @override
  String get backgroundOptimizationServiceUnknown =>
      'Background service status is unknown. Check again to confirm whether the service is running.';

  @override
  String get backgroundOptimizationServiceRunningDescription =>
      'The background service is running. Tasks can continue in the background.';

  @override
  String get backgroundOptimizationWebServiceUnsupported =>
      'Background services are not supported in web browsers. Keep this page open to continue tasks.';

  @override
  String get backgroundOptimizationLinuxTrayUnavailable =>
      'The desktop tray is unavailable (Linux builds require libayatana-appindicator3-dev). Closing the window will exit the app.';

  @override
  String get backgroundOptimizationDesktopTrayUnavailableDescription =>
      'The desktop tray is unavailable. Closing the window will exit the app.';

  @override
  String get backgroundOptimizationDesktopExitDescription =>
      'The app is set to exit when the desktop window closes. It will follow the existing exit confirmation flow and will not continue running in the tray.';

  @override
  String get backgroundOptimizationLinuxTrayDescription =>
      'The desktop tray is enabled. Closing the window hides the app in the system tray, where it continues running. Select “Show Main Window” in the tray menu to restore it. To exit completely, select “Quit Stroom” from the tray menu.';

  @override
  String get backgroundOptimizationDesktopTrayDescription =>
      'The desktop tray is enabled. Closing the window minimizes the app to the system tray, where it continues running. Click the tray icon or select “Show Main Window” from its menu to restore the window. To exit completely, select “Quit Stroom” from the tray menu.';

  @override
  String get backgroundOptimizationServiceNotRunningDescription =>
      'The background service is not running. Select “Start Service” below, or view the platform guides to learn how to optimize background activity.';

  @override
  String get notificationSettingsPageTitle =>
      'Notification Permission Settings';

  @override
  String get notificationSettingsWebUnsupported =>
      'Notifications are not supported in web browsers';

  @override
  String get notificationSettingsChecking => 'Checking…';

  @override
  String get notificationSettingsPermissionGranted =>
      'Notification permission granted';

  @override
  String get notificationSettingsPermissionDenied =>
      'Notification permission not granted';

  @override
  String get notificationSettingsPermissionRestricted =>
      'Notification permission restricted';

  @override
  String get notificationSettingsPermissionBlocked =>
      'Notification permission permanently blocked';

  @override
  String get notificationSettingsPermissionProvisional =>
      'Provisional notification permission';

  @override
  String get notificationSettingsWebGuide =>
      'System notifications are not supported in web browsers.';

  @override
  String get notificationSettingsCheckingPermission =>
      'Checking notification permission…';

  @override
  String get notificationSettingsPermissionGrantedGuide =>
      'Notification permission is granted. You can enable task completion notifications to receive system alerts when a task completes or fails.';

  @override
  String get notificationSettingsPermissionDeniedGuide =>
      'Notification permission has not been granted. Select the button below to request permission, or enable notifications for Stroom in system settings.';

  @override
  String get notificationSettingsPermissionRestrictedGuide =>
      'Notification permission is restricted by the system, for example by parental controls. Check Stroom’s notification settings in system settings.';

  @override
  String get notificationSettingsEnvironment => 'System Environment';

  @override
  String get notificationSettingsPermissionSection => 'Notification Permission';

  @override
  String get notificationSettingsPlatformGuides => 'Platform Guide';

  @override
  String get notificationSettingsGuideIntro =>
      'Follow these steps for your operating system to enable notifications for Stroom.';

  @override
  String get notificationSettingsTaskCompleteTitle =>
      'Task Completion Notifications';

  @override
  String get notificationSettingsTaskCompleteDescription =>
      'Send a notification when a task completes or fails';

  @override
  String get notificationSettingsCheckAgain => 'Check Again';

  @override
  String get notificationSettingsOpenSystemSettings => 'Open System Settings';

  @override
  String get notificationSettingsRequestPermission => 'Request Permission';

  @override
  String get notificationSettingsGuideUnsupported =>
      'Notification setup guides are not available for this platform.';

  @override
  String get notificationSettingsUsageReason =>
      'To send notifications when tasks complete';

  @override
  String get notificationSettingsAndroidEnableTitle => 'Enable Notifications';

  @override
  String get notificationSettingsAndroidEnableDescription =>
      'Go to Settings → Apps → Stroom → Notification Management and allow notifications. If you cannot find Stroom, make sure it is installed. If notifications are disabled, turn them on.';

  @override
  String get notificationSettingsAndroidDndTitle => 'Check Do Not Disturb';

  @override
  String get notificationSettingsAndroidDndDescription =>
      'Go to Settings → Sound & Vibration → Do Not Disturb. Make sure it is off or that Stroom notifications are allowed.';

  @override
  String get notificationSettingsAndroidPopupTitle =>
      'Allow Notifications to Pop Up';

  @override
  String get notificationSettingsAndroidPopupDescription =>
      'Some Android systems, such as MIUI, EMUI, and ColorOS, require “Allow notifications” and “Allow pop-ups” to be enabled in App Info. Also consider turning off “Notification filtering” or “Smart notifications” for the app.';

  @override
  String get notificationSettingsReturnTitle => 'Return to This Page';

  @override
  String get notificationSettingsAndroidReturnDescription =>
      'After changing these settings, select “Check Again” to confirm the permission status. When permission is granted, you can enable task completion notifications.';

  @override
  String get notificationSettingsIosEnableDescription =>
      'Go to Settings → Notifications → Stroom and turn on “Allow Notifications”. Also enable Banners and Notification Center to stay up to date on task status.';

  @override
  String get notificationSettingsIosFocusTitle => 'Turn Off Focus';

  @override
  String get notificationSettingsIosFocusDescription =>
      'Go to Settings → Focus. Make sure Focus is off or add Stroom to the list of allowed apps. Focus can silence app notifications.';

  @override
  String get notificationSettingsIosReturnDescription =>
      'After changing these settings, select “Check Again” to confirm the permission status. On iOS, notification permission usually must be enabled manually in system settings.';

  @override
  String get notificationSettingsWindowsEnableTitle =>
      'Enable System Notifications';

  @override
  String get notificationSettingsWindowsEnableDescription =>
      'Go to Settings → System → Notifications & actions and turn on “Get notifications from apps and other senders”. Find Stroom in the app list below and make sure its notifications are on.';

  @override
  String get notificationSettingsWindowsFocusTitle =>
      'Add a Focus Assist Exception';

  @override
  String get notificationSettingsWindowsFocusDescription =>
      'Go to Settings → System → Focus Assist. Add Stroom to “Priority only” or turn Focus Assist off; Focus Assist can silence notifications.';

  @override
  String get notificationSettingsMacEnableTitle => 'Enable Notifications';

  @override
  String get notificationSettingsMacEnableDescription =>
      'Go to System Settings → Notifications → Stroom and turn on “Allow Notifications”. Also enable Banners and Notification Center.';

  @override
  String get notificationSettingsMacFocusDescription =>
      'Go to System Settings → Focus. Make sure Focus is off or add Stroom to the list of allowed apps.';

  @override
  String get notificationSettingsLinuxDesktopTitle =>
      'Check Desktop Notification Settings';

  @override
  String get notificationSettingsLinuxDesktopDescription =>
      'Depending on your desktop environment (GNOME, KDE, XFCE, etc.), go to System Settings → Notifications, find Stroom, and make sure notifications are on.';

  @override
  String get notificationSettingsLinuxDaemonTitle =>
      'Check the Notification Daemon';

  @override
  String get notificationSettingsLinuxDaemonDescription =>
      'Linux desktop environments need a notification daemon, such as notify-osd or dunst, to show system notifications. Make sure one is installed and running.';

  @override
  String get backupRestorePageTitle => 'Backup and Restore';

  @override
  String get backupRestoreSelectBackupCategory =>
      'Select at least one data category to back up';

  @override
  String get backupRestorePreparingData => 'Preparing data…';

  @override
  String get backupRestoreExportingBackup => 'Exporting backup';

  @override
  String get backupRestoreCollectingDatabase => 'Collecting database records…';

  @override
  String get backupRestoreProcessingSettings => 'Processing settings…';

  @override
  String get backupRestoreAddingTasks => 'Adding task files…';

  @override
  String get backupRestoreAddingPictures => 'Adding image files…';

  @override
  String get backupRestoreAddingAudio => 'Adding audio files…';

  @override
  String get backupRestoreAddingVideo => 'Adding video files…';

  @override
  String get backupRestoreAddingText => 'Adding text files…';

  @override
  String get backupRestoreAddingChat => 'Adding chat history and attachments…';

  @override
  String get backupRestoreCompressing => 'Compressing archive…';

  @override
  String get backupRestoreCompleted => 'Complete';

  @override
  String get backupRestoreSelectRestoreCategory =>
      'Select at least one data category to restore';

  @override
  String get backupRestoreConfirmRestore => 'Confirm Restore';

  @override
  String get backupRestoreSelectedCategories => 'Selected data categories:';

  @override
  String get backupRestoreRestoreInfo =>
      'Selected categories found in the backup will be restored to this device. All categories except built-in browser cookies replace the corresponding local data. Cookies are written by domain, name, and path; local cookies not included in the backup are preserved. Unselected categories and categories missing from the backup remain unchanged. Missing categories are skipped with a notice.';

  @override
  String get backupRestoreRestartNotice =>
      'Restart the app after restoring for the changes to take effect. Make sure your current work is saved.';

  @override
  String get backupRestoreCancel => 'Cancel';

  @override
  String get backupRestoreConfirmRestoreButton => 'Restore';

  @override
  String get backupRestoreIncompleteTitle => 'Restore Incomplete';

  @override
  String get backupRestoreIncompleteMessage =>
      'Data could not be fully restored and some data may have been cleared. Restart the app and try again.';

  @override
  String get backupRestoreSelectClearCategory =>
      'Select at least one data category to clear';

  @override
  String get backupRestoreClearingData => 'Clearing Data';

  @override
  String get backupRestoreDeletingCategories =>
      'Deleting selected data categories…';

  @override
  String get backupRestoreClearedTitle => 'Data Cleared';

  @override
  String get backupRestorePartiallyClearedTitle => 'Some Data Cleared';

  @override
  String get backupRestoreClearedMessage =>
      'Selected data was cleared. Restart the app for the changes to take effect.';

  @override
  String get backupRestorePartialClearMessage =>
      'Other selected data was cleared. This platform cannot fully clear built-in browser website storage (localStorage, IndexedDB, etc.), so browser data that could not be cleared remains. Restart the app for the cleared data to take effect.';

  @override
  String backupRestoreClearFailed(String error) {
    return 'Could not clear data: $error';
  }

  @override
  String get backupRestoreClearIncompleteTitle => 'Clear Incomplete';

  @override
  String get backupRestoreClearIncompleteMessage =>
      'Some data could not be cleared. Restart the app and try clearing it again.';

  @override
  String backupRestoreAnkiExportSuccess(String path) {
    return 'Anki deck exported to: $path';
  }

  @override
  String backupRestoreExportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get backupRestoreApkgRequired => 'Select an .apkg file';

  @override
  String backupRestoreImportFailed(String error) {
    return 'Import failed: $error';
  }

  @override
  String backupServiceExportSavedTo(String location) {
    return 'Backup saved to: $location';
  }

  @override
  String backupServiceExportFailed(String error) {
    return 'Backup failed: $error';
  }

  @override
  String backupServiceRestoreFailed(String error) {
    return 'Restore failed: $error';
  }

  @override
  String get backupServiceNoBackupFolderSelected =>
      'No backup folder has been selected. Authorize one during startup.';

  @override
  String get backupRestoreRestoreSuccessTitle => 'Data Restored';

  @override
  String get backupRestoreRestoredMessage =>
      'Data was restored from the backup. Restart the app to use the restored data.';

  @override
  String get backupRestoreExitApp => 'Quit App';

  @override
  String get backupRestoreRestartNow => 'Restart Now';

  @override
  String get backupRestoreSkippedTitle => 'Some Data Skipped';

  @override
  String get backupRestoreNothingRestoredTitle => 'No Data Restored';

  @override
  String get backupRestoreGotIt => 'Got it';

  @override
  String backupRestoreSkippedCategories(String categories) {
    return 'The backup did not confirm restorable content for these selected categories, so they were skipped and existing data was kept: $categories.';
  }

  @override
  String get backupRestoreSkippedTasksLegacy =>
      'In older backups, an empty task file cannot distinguish an empty task list from tasks not exported by that platform. To avoid overwriting current tasks, the task category was skipped and existing data was kept.';

  @override
  String get backupRestoreSkippedCookies =>
      'The backup contains no built-in browser cookies to import, so this category was skipped and existing cookies were kept.';

  @override
  String get backupRestoreSkippedWebsiteData =>
      'The website storage directory in this older backup was skipped. Cookies can still be imported separately if the archive contains them and that category is selected.';

  @override
  String get backupRestoreApkgTitle => 'Anki Deck';

  @override
  String get backupRestoreApkgInfoTitle => 'Import or Export an Anki Deck';

  @override
  String get backupRestoreApkgInfoMessage =>
      'Includes card information only, not media';

  @override
  String get backupRestoreApkgDescription =>
      'Import or export Anki decks in .apkg format';

  @override
  String get backupRestoreExportingApkg => 'Exporting…';

  @override
  String get backupRestoreExportApkg => 'Export .apkg';

  @override
  String get backupRestoreImportingApkg => 'Importing…';

  @override
  String get backupRestoreImportApkg => 'Import .apkg';

  @override
  String get backupRestoreCategoryHeading =>
      'Choose Data Categories to Back Up or Restore';

  @override
  String get backupRestoreExporting => 'Exporting…';

  @override
  String get backupRestoreExportBackup => 'Export Backup';

  @override
  String get backupRestoreRestoring => 'Restoring…';

  @override
  String get backupRestoreChooseBackup => 'Choose Backup File and Restore';

  @override
  String get backupRestoreClearSelected => 'Clear Selected Data';

  @override
  String get backupRestoreClearDescription =>
      'Clear the selected data categories directly without a backup file. Unselected categories will remain unchanged. This action cannot be undone.';

  @override
  String get backupRestoreClearing => 'Clearing…';

  @override
  String get backupRestoreCategoryChat => 'Chat History and Attachments';

  @override
  String get backupRestoreCategoryChatDescription =>
      'Chat conversations, message content, and attachments';

  @override
  String get backupRestoreCategorySettings => 'Settings';

  @override
  String get backupRestoreCategorySettingsDescription =>
      'App configuration, provider settings, and interface preferences';

  @override
  String get backupRestoreCategoryPictures => 'Images';

  @override
  String get backupRestoreCategoryPicturesDescription =>
      'Photos and thumbnails';

  @override
  String get backupRestoreCategoryAudio => 'Audio';

  @override
  String get backupRestoreCategoryAudioDescription =>
      'Speech synthesis and recordings';

  @override
  String get backupRestoreCategoryVideos => 'Videos';

  @override
  String get backupRestoreCategoryVideosDescription => 'Video files';

  @override
  String get backupRestoreCategoryTexts => 'Text';

  @override
  String get backupRestoreCategoryTextsDescription => 'Text documents';

  @override
  String get backupRestoreCategoryTasks => 'Tasks';

  @override
  String get backupRestoreCategoryTasksDescription => 'Background task records';

  @override
  String get backupRestoreCategoryAnki => 'Anki Flashcard Data';

  @override
  String get backupRestoreCategoryAnkiDescription => 'Anki database';

  @override
  String get backupRestoreAnkiDataInfoTitle => 'Anki Flashcard Data';

  @override
  String get backupRestoreAnkiDataInfoMessage =>
      'Backing up or restoring Anki flashcard data also includes card media in the collection.media directory.';

  @override
  String get backupRestoreAnkiDataInfoTooltip => 'About Anki Flashcard Data';

  @override
  String get backupRestoreCategoryBrowser => 'Built-in Browser Data';

  @override
  String get backupRestoreCategoryBrowserDescription =>
      'Backs up and restores cookies only; clearing also removes supported website storage';

  @override
  String get backupRestoreViewInfo => 'View information';

  @override
  String get backupRestoreApkgInfoTooltip =>
      'About Anki Deck Import and Export';

  @override
  String get backupRestoreConfirmClear => 'Confirm Clear';

  @override
  String get backupRestoreClearCategoriesIntro =>
      'The following data categories will be cleared without using a backup file:';

  @override
  String get backupRestoreBrowserClearUnsupported =>
      'This platform cannot fully clear built-in browser website storage (localStorage, IndexedDB, etc.). Confirming clears the other selected data; browser data that cannot be cleared will remain.';

  @override
  String get backupRestoreUnselectedUnchanged =>
      'Unselected categories will remain unchanged.';

  @override
  String get backupRestoreClearWarning =>
      'This action cannot be undone. Restart the app after clearing for the changes to take effect.';

  @override
  String backupRestoreConfirmClearCountdown(int seconds) {
    return 'Clear ($seconds)';
  }

  @override
  String get backgroundOptimizationBrowserEnvironment => 'Browser environment';

  @override
  String get backupRestoreIntro =>
      'Export selected data categories manually. During import, only selected categories found in the archive are restored. A missing category or required file is skipped with a notice, and unselected categories remain unchanged. You can also clear selected categories directly.';

  @override
  String get backupRestoreOtherSelectedRestored =>
      'The other selected data was restored. Restart the app for the changes to take effect.';

  @override
  String get notificationSettingsPermissionBlockedGuide =>
      'Notifications are blocked. Open system settings and allow notifications for Stroom.';

  @override
  String get notificationSettingsPermissionBlockedAndroid =>
      'Notifications are blocked. Go to System Settings → Apps → Stroom → Notification Management and allow notifications.';

  @override
  String get notificationSettingsPermissionBlockedIos =>
      'Notifications are blocked. Go to System Settings → Stroom → Notifications and allow notifications.';

  @override
  String get textPreviewDiscardEditsTitle => 'Discard edits?';

  @override
  String get textPreviewUnsavedChangesConfirm =>
      'You have unsaved changes. Are you sure you want to discard them?';

  @override
  String get textPreviewCancel => 'Cancel';

  @override
  String get textPreviewDiscard => 'Discard';

  @override
  String get textPreviewFontSize => 'Adjust font size';

  @override
  String get textPreviewRestoreDefault => 'Restore default';

  @override
  String get textPreviewClose => 'Close';

  @override
  String textPreviewSaveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String get textPreviewUndo => 'Undo';

  @override
  String get textPreviewRedo => 'Redo';

  @override
  String get textPreviewSave => 'Save';

  @override
  String get textPreviewEdit => 'Edit';

  @override
  String get textPreviewChartEdit => 'Edit chart';

  @override
  String textStorageSkipUnsupportedFormat(String format) {
    return 'Skipped unsupported format: $format';
  }

  @override
  String textStorageImportSuccess(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '# text files',
      one: '# text file',
    );
    return 'Imported $_temp0';
  }

  @override
  String textStorageImportFailed(String error) {
    return 'Import failed: $error';
  }

  @override
  String get textStorageSaved => 'Text saved';

  @override
  String get textStorageLoadFailed => 'Unable to load text content';

  @override
  String get textStorageReadFailed => 'Failed to read file data';

  @override
  String get textStorageExportTitle => 'Export text';

  @override
  String textStorageExportedTo(String path) {
    return 'Exported to: $path';
  }

  @override
  String textStorageExportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get textStorageChooseExportDirectory => 'Choose export directory';

  @override
  String get textStorageFolderExportTitle => 'Export folder';

  @override
  String get textStorageWebFolderExportInfo =>
      'The browser cannot select an export directory. A ZIP file that preserves the folder structure will be downloaded.';

  @override
  String get textStorageCancel => 'Cancel';

  @override
  String get textStorageDownloadZip => 'Download ZIP file';

  @override
  String textStorageExportedFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '# files',
      one: '# file',
    );
    return 'Exported $_temp0';
  }

  @override
  String get textStorageExportFolderTitle => 'Export text folder';

  @override
  String textStorageCopyFailed(String error) {
    return 'Copy failed: $error';
  }

  @override
  String get textStorageCreateNew => 'New';

  @override
  String get textStorageImport => 'Import';

  @override
  String get textStorageTitle => 'Text';

  @override
  String get textStorageExportToLocal => 'Export to local';

  @override
  String get textCreateEnterTitle => 'Please enter a title';

  @override
  String textCreateSaveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String get textCreateNewTitle => 'New';

  @override
  String get textCreateSave => 'Save';

  @override
  String get textCreateTitleLabel => 'Title';

  @override
  String get textCreateTitleHint => 'Enter text title';

  @override
  String get textCreateFormatLabel => 'Format';

  @override
  String get textCreateContentLabel => 'Text content';

  @override
  String get textCreateContentHint => 'Enter text content...';

  @override
  String platformTutorialPlatformSubtitle(Object platform) {
    return '$platform background optimization tutorial';
  }

  @override
  String platformTutorialDetailTitle(Object platform) {
    return '$platform background running guide';
  }

  @override
  String platformTutorialGuideTitle(Object platform) {
    return '$platform background optimization guide';
  }

  @override
  String platformTutorialGuideIntro(Object platform) {
    return 'These steps can help optimize Stroom’s background experience on $platform devices so tasks can continue running in the background.';
  }

  @override
  String get platformTutorialStepsHeading => 'Optimization steps';

  @override
  String get platformTutorialTipsHeading => 'Tip';

  @override
  String get platformTutorialTipsDescription =>
      'After completing these settings, return to the “Background Optimization” page and check that the status has updated. If you still have problems, see another platform’s guide or report the issue on GitHub.';

  @override
  String get platformTutorialAndroidStep1Title =>
      'Turn off battery optimization';

  @override
  String get platformTutorialAndroidStep1Description =>
      'Open Settings → Apps → Stroom → Battery, then choose “Unrestricted” or “Don’t optimize.” You can also tap “Ignore battery optimization” on this app’s “Background Optimization” page to add Stroom to the system power-saving allowlist. Paths vary by device brand.';

  @override
  String get platformTutorialAndroidStep2Title => 'Allow background activity';

  @override
  String get platformTutorialAndroidStep2Description =>
      'Open Settings → Apps → Stroom and enable “Allow background activity” and “Allow auto-start.” Some phones also require allowing auto-start in Security Center or Phone Manager.';

  @override
  String get platformTutorialAndroidStep3Title => 'Lock the background process';

  @override
  String get platformTutorialAndroidStep3Description =>
      'In the recent-apps view, swipe down on the Stroom card or tap its lock icon to prevent the system from clearing the app.';

  @override
  String get platformTutorialAndroidStep4Title =>
      'Allow notifications (Android 13+)';

  @override
  String get platformTutorialAndroidStep4Description =>
      'Android 13 and later require notification permission. Without it, the foreground notification for the background service is hidden, though the service still runs. The app requests permission when you first tap “Start service,” or you can enable it in Settings → Apps → Stroom → Notifications.';

  @override
  String get platformTutorialAndroidStep5Title => 'Ignore battery optimization';

  @override
  String get platformTutorialAndroidStep5Description =>
      'When you enable “Task completion notifications” in Stroom, the app requests the related permission. You can also check that Stroom is set to “Don’t optimize” in Settings → Apps → Special app access → Battery optimization.';

  @override
  String get platformTutorialAndroidStep6Title =>
      'Auto-start and background management on Android devices';

  @override
  String get platformTutorialAndroidStep6Description =>
      'Device manufacturers often add their own background controls:\n• Xiaomi/Redmi (MIUI/HyperOS): Settings → Apps → Permissions → Autostart; allow Stroom. Then open Battery → App battery saver → Stroom → No restrictions.\n• Huawei/Honor (EMUI/HarmonyOS): Settings → Apps → App launch → Stroom → Manage manually; allow auto-launch, secondary launch, and background activity.\n• OPPO/OnePlus/realme (ColorOS): Settings → Battery → App battery management → Stroom; allow full background activity.\n• vivo/iQOO (OriginOS): iManager → App management → Autostart; allow Stroom.';

  @override
  String get platformTutorialAndroidStep7Title =>
      'Turn off lock-screen cleanup and power-saving modes';

  @override
  String get platformTutorialAndroidStep7Description =>
      'Open Settings → Battery and turn off “Power saving” or “Ultra power saving.” Also set “Clear memory after locking” to “Don’t clear.” Power-saving modes restrict background activity and may affect task completion.';

  @override
  String get platformTutorialIosStep1Title => 'Enable Background App Refresh';

  @override
  String get platformTutorialIosStep1Description =>
      'Open Settings → General → Background App Refresh, find Stroom, and turn it on. Choose “Wi-Fi & Cellular Data” for the best experience.';

  @override
  String get platformTutorialIosStep2Title => 'Allow notifications';

  @override
  String get platformTutorialIosStep2Description =>
      'Open Settings → Notifications → Stroom and turn on “Allow Notifications.” Enable both banners and Notification Center so you can see task updates promptly.';

  @override
  String get platformTutorialIosStep3Title => 'Turn off Low Power Mode';

  @override
  String get platformTutorialIosStep3Description =>
      'Open Settings → Battery and turn off “Low Power Mode.” The system restricts background activity while this mode is on.';

  @override
  String get platformTutorialIosStep4Title =>
      'Understand iOS background limits';

  @override
  String get platformTutorialIosStep4Description =>
      'Versions before iOS 26 do not allow apps to stay in the background like Android apps. The system gives apps brief execution time only at certain times, such as Background App Refresh, location updates, or audio playback, and may suspend long-running tasks. We recommend:\n• Keep Stroom in the foreground for long-running tasks.\n• Return to the app periodically to refresh its background time.\n• Turn on “Task completion notifications” for important tasks.';

  @override
  String get platformTutorialIosStep5Title => 'Background tips while tasks run';

  @override
  String get platformTutorialIosStep5Description =>
      'iOS 26 and later support persistent background tasks. Tasks usually continue if you switch apps or lock the screen, though the system may stop them when resources are scarce; progress appears on the Lock Screen.\n\nEarlier iOS versions do not support persistent background tasks. Return to the app every few minutes (5–10 minutes is a guideline; the system decides) to refresh background time and prevent suspension.\n\nOn every version, do not swipe Stroom away in the app switcher; doing so immediately stops all running tasks.';

  @override
  String get platformTutorialIosStep6Title => 'Keep the app in the foreground';

  @override
  String get platformTutorialIosStep6Description =>
      'On versions earlier than iOS 26, apps have limited background time. For long-running tasks, keep Stroom in the foreground or return to it periodically to extend that time.';

  @override
  String get platformTutorialWindowsStep1Title =>
      'Minimize when closing the window';

  @override
  String get platformTutorialWindowsStep1Description =>
      'By default, clicking the window’s close button minimizes Stroom to the system tray (near the clock) so it can keep running. Restore it from the tray icon or “Show main window” menu. Do not quit while tasks are running. To exit, use “Exit application completely” on the “Background Optimization” page or choose “Quit Stroom” from the tray menu.';

  @override
  String get platformTutorialWindowsStep2Title => 'Turn off Battery Saver';

  @override
  String get platformTutorialWindowsStep2Description =>
      'Open Settings → System → Power & sleep and turn off Battery Saver. Alternatively, configure it to turn on only when the battery falls below a chosen level.';

  @override
  String get platformTutorialWindowsStep3Title => 'Allow background apps';

  @override
  String get platformTutorialWindowsStep3Description =>
      'Open Settings → Privacy & security → Background apps, find Stroom, and make sure it is enabled. On Windows 11, go to Settings → Apps → Installed apps → Stroom → Advanced options → Background app permissions and choose “Always.”';

  @override
  String get platformTutorialWindowsStep4Title =>
      'Turn off sleep mode (optional)';

  @override
  String get platformTutorialWindowsStep4Description =>
      'To keep Stroom running for long periods, open Settings → System → Power and set “Sleep” to “Never” (when plugged in only).';

  @override
  String get platformTutorialWindowsStep5Title => 'Add Stroom to startup';

  @override
  String get platformTutorialWindowsStep5Description =>
      'Open Task Manager (Ctrl+Shift+Esc) → Startup, find Stroom, and right-click “Enable.” Or open Settings → Apps → Startup and turn on Stroom.';

  @override
  String get platformTutorialMacosStep1Title =>
      'Minimize when closing the window';

  @override
  String get platformTutorialMacosStep1Description =>
      'By default, closing the window keeps Stroom running in the menu bar (top-right of the screen). Click its menu bar icon or choose “Show main window” to restore it. Do not quit while tasks are running. To exit, use “Exit application completely” on the “Background Optimization” page or choose “Quit Stroom” from the menu bar menu.';

  @override
  String get platformTutorialMacosStep2Title => 'Allow notifications';

  @override
  String get platformTutorialMacosStep2Description =>
      'Open System Settings → Notifications → Stroom and turn on “Allow Notifications.” We recommend enabling both banners and Notification Center.';

  @override
  String get platformTutorialMacosStep3Title =>
      'Turn off Low Power Mode (MacBook)';

  @override
  String get platformTutorialMacosStep3Description =>
      'Open System Settings → Battery → Power Adapter and turn off “Low Power Mode.” This mode restricts background activity.';

  @override
  String get platformTutorialMacosStep4Title => 'Keep the app active';

  @override
  String get platformTutorialMacosStep4Description =>
      'macOS places few restrictions on background apps. For long-running tasks, leave the Stroom window open. Avoid force-quitting the app; closing the window is enough.';

  @override
  String get platformTutorialMacosStep5Title => 'Launch at login (optional)';

  @override
  String get platformTutorialMacosStep5Description =>
      'Open System Settings → General → Login Items and add Stroom so it starts automatically when your computer starts.';

  @override
  String get platformTutorialLinuxStep1Title =>
      'Minimize when closing the window';

  @override
  String get platformTutorialLinuxStep1Description =>
      'By default, closing the window hides Stroom in the system tray (requires a desktop environment with StatusNotifierItem support and libayatana-appindicator3-dev at build time). Restore it from the tray menu using “Show main window.” Do not quit while tasks are running. To exit, use “Exit application completely” on the “Background Optimization” page or choose “Quit Stroom” from the tray menu.';

  @override
  String get platformTutorialLinuxStep2Title => 'Desktop environment settings';

  @override
  String get platformTutorialLinuxStep2Description =>
      'Depending on your desktop environment (GNOME, KDE, XFCE, etc.), open System Settings → Apps, find Stroom, and make sure background activity is not restricted.';

  @override
  String get platformTutorialLinuxStep3Title =>
      'Use a systemd service (optional)';

  @override
  String get platformTutorialLinuxStep3Description =>
      'For long-running background work, create a systemd user service. Create a stroom.service file under ~/.config/systemd/user/ and set ExecStart to the Stroom executable.';

  @override
  String get platformTutorialLinuxStep4Title => 'Disable sleep';

  @override
  String get platformTutorialLinuxStep4Description =>
      'For a server or desktop that needs to run for a long time, set HandleLidSwitch=ignore in /etc/systemd/logind.conf to prevent sleep when the lid closes.';

  @override
  String get platformTutorialLinuxStep5Title => 'Enable autostart';

  @override
  String get platformTutorialLinuxStep5Description =>
      'In GNOME, use Tweaks → Startup Applications → Add Stroom. Or create a stroom.desktop file under ~/.config/autostart/.';

  @override
  String get platformTutorialWebStep1Title => 'Keep the tab open';

  @override
  String get platformTutorialWebStep1Description =>
      'Web browsers do not support background services. Keep the Stroom tab open while tasks run; closing the tab or refreshing the page immediately interrupts them.';

  @override
  String get platformTutorialWebStep2Title =>
      'Prevent the browser from suspending the tab';

  @override
  String get platformTutorialWebStep2Description =>
      'Browsers may freeze inactive background tabs to save resources. Keep the Stroom tab in the foreground while tasks run, or interact with the page periodically to keep it active.';

  @override
  String get browserNavigationFailed =>
      'Page navigation failed; address restored';

  @override
  String get browserAddressHint => 'Enter a web address';

  @override
  String get browserUserScripts => 'User scripts';

  @override
  String get browserSwitchToMobile => 'Switch to mobile view';

  @override
  String get browserSwitchToDesktop => 'Switch to desktop view';

  @override
  String get browserUaSwitchedDesktop => 'Switched to desktop user agent';

  @override
  String get browserUaSwitchedMobile => 'Switched to mobile user agent';

  @override
  String get browserCookieRetentionOnTooltip => 'Cookie persistence (on)';

  @override
  String get browserCookieRetentionOffTooltip => 'Cookie persistence (off)';

  @override
  String get browserCookiePersistenceEnabled => 'Cookie persistence enabled';

  @override
  String get browserCookiePersistenceDisabled => 'Cookie persistence disabled';

  @override
  String get browserSniffPanelHideTooltip => 'Hide sniff panel';

  @override
  String get browserSniffPanelShowTooltip => 'Show sniff panel';

  @override
  String get browserAdd => 'Add';

  @override
  String get browserNoScripts => 'No scripts yet. Tap “Add” to create one.';

  @override
  String get browserUnnamedScript => 'Untitled script';

  @override
  String browserScriptMatchCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count matching rules',
      one: '$count matching rule',
    );
    return '$_temp0';
  }

  @override
  String get browserScriptOriginManual => 'Added manually';

  @override
  String browserScriptVersion(Object version) {
    return '@version $version';
  }

  @override
  String get browserScriptEnabled => 'Enabled';

  @override
  String get browserScriptDisabled => 'Disabled';

  @override
  String get browserScriptRuntimeError =>
      'This script encountered a runtime error. Check its code and page compatibility.';

  @override
  String get browserScriptDelete => 'Delete';

  @override
  String get browserDeleteScriptTitle => 'Delete script?';

  @override
  String get browserDeleteScriptConfirmation =>
      'This script will be removed from this browser. This action cannot be undone.';

  @override
  String get browserEditScript => 'Edit script';

  @override
  String get browserScriptName => 'Script name';

  @override
  String get browserScriptCode => 'Script code (JavaScript)';

  @override
  String get browserAddScriptMethod => 'Choose how to add a script';

  @override
  String get browserImportFromUrl => 'Import from URL';

  @override
  String get browserEnterManually => 'Enter manually';

  @override
  String get browserScriptTrustWarningTitle => 'Only import scripts you trust';

  @override
  String get browserScriptTrustWarning =>
      'Only add scripts you trust, or they may leak data. Scripts can read or modify webpage content.';

  @override
  String get browserContinue => 'Continue';

  @override
  String get browserManualUserscriptLabel => 'Tampermonkey userscript';

  @override
  String get browserScriptImportUrl => 'Script URL';

  @override
  String get browserScriptImportFetch => 'Fetch preview';

  @override
  String get browserScriptPreview => 'Script source preview';

  @override
  String get browserScriptImportInvalidUrl => 'Enter a valid HTTPS URL.';

  @override
  String get browserScriptImportUnsupportedUrl =>
      'Use a Greasy Fork .user.js URL or a GitHub Raw URL.';

  @override
  String get browserScriptImportRedirectedUrl =>
      'The URL redirected to an unsupported or insecure address.';

  @override
  String get browserScriptImportNotScript =>
      'The response is empty or does not appear to be a JavaScript script.';

  @override
  String get browserScriptImportNetworkError =>
      'Could not fetch the script. Check the URL and your connection.';

  @override
  String browserScriptImportHttpError(Object status) {
    return 'The server returned HTTP $status.';
  }

  @override
  String get browserCancel => 'Cancel';

  @override
  String get browserSave => 'Save';

  @override
  String get browserCookiesConfirmClear => 'Confirm clearing';

  @override
  String get browserCookiesConfirmClearAll =>
      'Clear all cookies?\nThis action cannot be undone.';

  @override
  String get browserCookiesClear => 'Clear';

  @override
  String get browserCookiesCancel => 'Cancel';

  @override
  String get browserCookiesClearedAll => 'All cookies cleared';

  @override
  String get browserCookiesClearFailed => 'Could not clear. Try again.';

  @override
  String browserCookiesClearedDomain(Object domain) {
    return 'All cookies for $domain cleared';
  }

  @override
  String browserCookiesClearDomainConfirm(Object domain) {
    return 'Clear all cookies for $domain?';
  }

  @override
  String get browserCookiesPageTitle => 'Browser data management';

  @override
  String get browserCookiesRetentionTitle => 'Keep cookies when exiting';

  @override
  String get browserCookiesRetentionOn =>
      'Enabled — cookies are kept when exiting';

  @override
  String get browserCookiesRetentionOff =>
      'Disabled — cookies are cleared when exiting';

  @override
  String get browserCookiesClearAllTitle => 'Clear all cookies';

  @override
  String get browserCookiesClearAllDescription =>
      'Delete all saved website cookies';

  @override
  String get browserCookiesEmptyTitle => 'No persistent data';

  @override
  String get browserCookiesEmptyDescription =>
      'Use the built-in browser and enable cookie persistence to see saved data here.';

  @override
  String browserCookiesStoredCount(Object count) {
    return 'Stored cookies ($count)';
  }

  @override
  String browserCookiesDomainCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cookies',
      one: '$count cookie',
    );
    return '$_temp0';
  }

  @override
  String get browserCookiesClearDomainTooltip =>
      'Clear all cookies for this domain';

  @override
  String get browserCookiesDeleteOneTooltip => 'Delete this cookie';

  @override
  String get browserCookiesDeletedOne => 'Cookie deleted';

  @override
  String get browserCookiesDeleteFailed => 'Could not delete. Try again.';

  @override
  String get browserCookiesEmptyValue => '(empty value)';

  @override
  String get platformTutorialPageTitle => 'Platform tutorials';

  @override
  String get browserRecoveryOpenPage => 'Open recovery page';

  @override
  String galleryUnsupportedPreview(String format) {
    return 'Preview is not supported for .$format files';
  }

  @override
  String get errorOperationFailed => 'The operation could not be completed.';

  @override
  String get errorOperationFailedTryAgain =>
      'The operation could not be completed. Please try again.';

  @override
  String galleryCameraFailed(String error) {
    return 'Could not take a photo: $error';
  }

  @override
  String get galleryPhotoSaved => 'Photo saved';

  @override
  String galleryUnsupportedImportFormat(String format) {
    return 'Skipped unsupported format: $format';
  }

  @override
  String galleryImportImagesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '# images',
      one: '# image',
    );
    return 'Imported $_temp0';
  }

  @override
  String galleryImportVideosCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '# videos',
      one: '# video',
    );
    return 'Imported $_temp0';
  }

  @override
  String galleryImportFailed(String error) {
    return 'Import failed: $error';
  }

  @override
  String get galleryFileReadFailed => 'Could not read file data';

  @override
  String get galleryExportImageTitle => 'Export image';

  @override
  String get galleryExportVideoTitle => 'Export video';

  @override
  String galleryExportedTo(String path) {
    return 'Exported to: $path';
  }

  @override
  String galleryExportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get galleryChooseExportDirectory => 'Choose export directory';

  @override
  String galleryExportedFilesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '# files',
      one: '# file',
    );
    return 'Exported $_temp0';
  }

  @override
  String get galleryFolderExportTitle => 'Export folder';

  @override
  String get galleryWebFolderExportInfo =>
      'The browser cannot select an export directory. A ZIP file that preserves the folder structure will be downloaded.';

  @override
  String get galleryDownloadZip => 'Download ZIP file';

  @override
  String get galleryExportImageFolderTitle => 'Export image folder';

  @override
  String get galleryExportVideoFolderTitle => 'Export video folder';

  @override
  String get galleryImagePageTitle => 'Gallery';

  @override
  String get galleryVideoPageTitle => 'Videos';

  @override
  String get galleryTakePhoto => 'Take photo';

  @override
  String get galleryRecordVideo => 'Record';

  @override
  String get galleryImport => 'Import';

  @override
  String get galleryExportToLocal => 'Export to local';

  @override
  String get galleryPlayVideo => 'Play';

  @override
  String galleryCopyFailed(String error) {
    return 'Copy failed: $error';
  }

  @override
  String get galleryVideoSaved => 'Video saved';

  @override
  String galleryVideoRecordFailed(String error) {
    return 'Recording failed: $error';
  }

  @override
  String get galleryVideoLoadFailed => 'Could not load video';

  @override
  String get imageEditorSaveImageTitle => 'Save image';

  @override
  String get imageEditorSaveImagePrompt => 'Choose how to save the image:';

  @override
  String get imageEditorOverwrite => 'Overwrite';

  @override
  String get imageEditorSaveAs => 'Save as';

  @override
  String get imageEditorSavePhotoTitle => 'Save photo';

  @override
  String get imageEditorSavePhotoPrompt => 'Save this photo?';

  @override
  String get imageEditorDiscard => 'Discard';

  @override
  String get imageEditorDoneLoading => 'Generating image. Please wait…';

  @override
  String imageEditorQuickTitle(String fileName) {
    return 'Quick edit – $fileName';
  }

  @override
  String get imageEditorNotReady =>
      'The editor is not ready. Please try again in a moment.';

  @override
  String imageEditorProcessingFailed(String error) {
    return 'Could not process image: $error';
  }

  @override
  String get imageEditorLoadFailed => 'Could not load image';

  @override
  String get imageEditorProcessing => 'Processing image. Please wait…';

  @override
  String get imageEditorRotateLeft => 'Rotate left';

  @override
  String get imageEditorRotateRight => 'Rotate right';

  @override
  String get imageEditorFlip => 'Flip';

  @override
  String get imageEditorCrop => 'Crop';

  @override
  String get imageViewerImageSavedAsCopy => 'Image saved as a copy';

  @override
  String get imageViewerImageUpdated => 'Image updated';

  @override
  String imageViewerSaveFailed(String error) {
    return 'Could not save image: $error';
  }

  @override
  String get imageViewerInvalidIndex => 'Invalid image index';

  @override
  String get galleryExportImageArchiveFileName => 'image-export.zip';

  @override
  String get galleryExportVideoArchiveFileName => 'video-export.zip';

  @override
  String get galleryExportImageFolderArchiveFileName =>
      'image-folder-export.zip';

  @override
  String get galleryExportVideoFolderArchiveFileName =>
      'video-folder-export.zip';

  @override
  String get catCatchPageTitle => 'Web Resource Downloader';

  @override
  String get catCatchAddTask => 'Add task';

  @override
  String get catCatchOpenBrowser => 'Built-in browser';

  @override
  String get catCatchEmptyState => 'No download tasks yet';

  @override
  String get catCatchEmptyStateHint =>
      'Tap + in the top right to add a download task';

  @override
  String get catCatchInvalidCapturedUrl => 'The captured URL is invalid';

  @override
  String catCatchCapturedFromBrowser(String url) {
    return 'Captured from browser: $url';
  }

  @override
  String get catCatchEnterValidUrl => 'Enter at least one valid URL';

  @override
  String get catCatchTaskAdded => 'Task added';

  @override
  String catCatchTasksAdded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tasks added',
      one: '$count task added',
    );
    return '$_temp0';
  }

  @override
  String get catCatchViewTaskList => 'View task list';

  @override
  String get catCatchUrlHint => 'Enter a video/audio webpage URL';

  @override
  String get catCatchDeleteTask => 'Delete this task';

  @override
  String get catCatchHour => 'Hours';

  @override
  String get catCatchMinute => 'Minutes';

  @override
  String get catCatchSecond => 'Seconds';

  @override
  String get catCatchDurationPreview => 'Preview: ';

  @override
  String get catCatchDurationFormat => 'hr:min:sec';

  @override
  String get catCatchDurationFilterHint =>
      'Optional: filter video resources by duration. Leave blank to show all resources for selection';

  @override
  String get catCatchVideoSaveTo => 'Save video to';

  @override
  String get catCatchAudioSaveTo => 'Save audio to';

  @override
  String catCatchTaskCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tasks added',
      one: '$count task added',
    );
    return '$_temp0';
  }

  @override
  String get catCatchStartAnalysis => 'Analyze';

  @override
  String get catCatchVideoFolderTitle => 'Video save folder';

  @override
  String get catCatchAudioFolderTitle => 'Audio save folder';

  @override
  String get catCatchRootFolder => 'Root folder';

  @override
  String connectivityTestTitle(String title) {
    return '$title · Connectivity Test';
  }

  @override
  String get connectivityTestJsonLabel => 'Test content (JSON)';

  @override
  String get connectivityTestJsonHelp =>
      'You can run or save changes directly. MCP uses read-only tools/list; search tools can change query/count; Todo is read-only by default.';

  @override
  String connectivityTestSaveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String get connectivityTestSaved => 'Test content saved';

  @override
  String get connectivityTestClose => 'Close';

  @override
  String get connectivityTestSaveContent => 'Save Content';

  @override
  String get connectivityTestTesting => 'Testing…';

  @override
  String get connectivityTestRun => 'Run Test';

  @override
  String get connectivityTestFailedSummary => 'Test could not be completed';

  @override
  String connectivityTestDurationSeconds(String seconds) {
    return '$seconds sec';
  }

  @override
  String connectivityTestDurationMilliseconds(int milliseconds) {
    return '$milliseconds ms';
  }

  @override
  String get messageSearchTitle => 'Search Messages';

  @override
  String get messageSearchHint => 'Search messages across all conversations...';

  @override
  String get messageSearchInitialState =>
      'Type a keyword to search messages in all conversations';

  @override
  String get messageSearchEmptyState => 'No matching messages found';

  @override
  String get messageSearchNewConversation => 'New conversation';

  @override
  String messageSearchMatchCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count matches',
      one: '$count match',
    );
    return '$_temp0';
  }

  @override
  String get filesTabText => 'Text';

  @override
  String get filesTabAudio => 'Audio';

  @override
  String get filesTabImages => 'Images';

  @override
  String get filesTabVideos => 'Videos';

  @override
  String get filesReorderTabs => 'Reorder Tabs';

  @override
  String get filesReorderCancel => 'Cancel';

  @override
  String get filesReorderDone => 'Done';

  @override
  String get bgTaskCancelled => 'Canceled';

  @override
  String bgTaskAsrError(String details) {
    return 'Speech transcription failed: $details';
  }

  @override
  String bgTaskAsrSaveError(String details) {
    return 'Saving speech transcription failed: $details';
  }

  @override
  String bgTaskOcrRequestSizeExceeded(int encodedBytes, int budgetBytes) {
    return 'OCR request JSON size is $encodedBytes bytes, exceeding the configured limit of $budgetBytes bytes.';
  }

  @override
  String bgTaskOcrError(String details) {
    return 'OCR failed: $details';
  }

  @override
  String bgTaskOcrSaveError(String details) {
    return 'Saving OCR results failed: $details';
  }

  @override
  String bgTaskOcrIncompleteError(String details) {
    return 'OCR result is incomplete: $details';
  }

  @override
  String get bgTaskOcrIncompleteFallback => 'Some OCR pages were not completed';

  @override
  String bgTaskProgressMetrics(
    String phaseElapsedMs,
    String completedRequests,
    String completedChunks,
    String chunkCount,
  ) {
    return ' · phase $phaseElapsedMs ms · $completedRequests requests · $completedChunks/$chunkCount chunks completed';
  }

  @override
  String bgTaskAsrUploadProgress(
    String chunk,
    String percent,
    String bytes,
    String metrics,
  ) {
    return 'Uploading audio$chunk $percent% · $bytes bytes$metrics';
  }

  @override
  String bgTaskAsrUploadChunk(String chunk, String metrics) {
    return 'Uploading audio$chunk$metrics';
  }

  @override
  String bgTaskAsrChunk(String index, String count) {
    return ' (chunk $index/$count)';
  }

  @override
  String bgTaskAsrTranscribing(String metrics) {
    return 'Transcribing$metrics';
  }

  @override
  String bgTaskAsrTranscribingChunk(
    String index,
    String count,
    String metrics,
  ) {
    return 'Transcribing (chunk $index/$count)$metrics';
  }

  @override
  String bgTaskAsrReceivingChunk(String index, String count, String metrics) {
    return 'Transcribing (receiving chunk $index/$count)$metrics';
  }

  @override
  String bgTaskAsrReceiveProgress(String percent, String metrics) {
    return 'Receiving result $percent%$metrics';
  }

  @override
  String get bgTaskAsrReceive => 'Receiving result';

  @override
  String bgTaskAsrCompletedChunks(String index, String count, String metrics) {
    return 'Transcribing ($index/$count chunks completed)$metrics';
  }

  @override
  String bgTaskAsrChunkReturned(String index, String count, String metrics) {
    return 'Transcribing (chunk $index/$count returned)$metrics';
  }

  @override
  String bgTaskOcrUploadPageProgress(
    String index,
    String total,
    String percent,
  ) {
    return 'Image $index/$total $percent%';
  }

  @override
  String bgTaskOcrUploadPagesProgress(String details) {
    return 'Uploading $details';
  }

  @override
  String bgTaskOcrUploadProgress(String percent) {
    return 'Uploading images $percent%';
  }

  @override
  String bgTaskAsrCheckpointUncertain(String details) {
    return 'ASR recovery checkpoint could not be saved; the request outcome is uncertain and the task was stopped: $details';
  }

  @override
  String bgTaskAsrCheckpointNotSent(String details) {
    return 'ASR recovery checkpoint could not be saved; this chunk was not sent and can be retried after fixing local storage: $details';
  }

  @override
  String bgTaskAsrCheckpointCancelled(String details) {
    return 'ASR chunk state could not be saved before cancellation; this chunk outcome remains uncertain: $details';
  }

  @override
  String bgTaskAsrRetryAudioSaveError(String details) {
    return 'Could not save ASR retry audio; the task was not sent: $details';
  }

  @override
  String get bgTaskAsrBatchAudioSaveError =>
      'Another audio file could not be saved; sending was canceled';

  @override
  String bgTaskOcrResultIncomplete(String finishReason) {
    return 'OCR returned an incomplete result (finish_reason=$finishReason)';
  }

  @override
  String ocrResultPageHeading(String index) {
    return 'Image $index';
  }

  @override
  String ocrResultPageHeadingWithName(String index, String name) {
    return 'Image $index: $name';
  }

  @override
  String get ocrPartialResultSuffix => ' (partial result)';

  @override
  String bgTaskOcrPagesIncomplete(String details) {
    return 'Some images were not fully recognized: $details';
  }

  @override
  String bgTaskOcrPageIncomplete(String index) {
    return 'Image $index: incomplete result';
  }

  @override
  String bgTaskOcrPageFailed(String index) {
    return 'Image $index: recognition failed';
  }

  @override
  String get bgTaskOcrPageFailureSeparator => '; ';

  @override
  String get bgTaskInterruptedOnRestart => 'Interrupted when the app restarted';

  @override
  String get bgTaskOcrErrorDetailsHidden => 'OCR error details were hidden';

  @override
  String get bgTaskErrorDetailsHidden => 'Error details were hidden';

  @override
  String get notificationBannerTaskCompletedHeading => 'Task completed';

  @override
  String get notificationBannerTaskFailedHeading => 'Task failed';

  @override
  String notificationTaskCompletedTitle(String typeLabel) {
    return 'Task completed: $typeLabel';
  }

  @override
  String notificationTaskFailedTitle(String typeLabel) {
    return 'Task failed: $typeLabel';
  }

  @override
  String notificationTaskCompletedBody(String title) {
    return '$title completed';
  }

  @override
  String notificationTaskFailedBody(String title, String error) {
    return '$title failed: $error';
  }

  @override
  String notificationGroupSummary(
    String typeLabel,
    int completedCount,
    int failedCount,
  ) {
    return '$typeLabel: $completedCount completed, $failedCount failed';
  }

  @override
  String get notificationSystemTypeTask => 'Task';

  @override
  String get notificationSystemTypeSynthesis => 'Synthesis';

  @override
  String get notificationSystemTypeDownload => 'Download';

  @override
  String get notificationSystemTypeFlow => 'Flow';

  @override
  String get notificationSystemTypeConversation => 'Conversation';

  @override
  String get notificationSystemTypeUnknown => 'Task';

  @override
  String get notificationTaskFlowInterrupted =>
      'This flow was interrupted and needs manual recovery.';

  @override
  String get notificationUnknownError => 'Unknown error';

  @override
  String get desktopTrayTooltip => 'Stroom is running in the background';

  @override
  String get desktopTrayOpen => 'Open Stroom';

  @override
  String get desktopTrayShowMainWindow => 'Show Main Window';

  @override
  String get desktopTrayQuitStroom => 'Quit Stroom';

  @override
  String get providerPresetExaDescription =>
      'Search the web, extract page content, and support in-depth research through Exa MCP, with semantic and keyword search.';

  @override
  String get providerPresetExaApiKeyHint =>
      'Get an API key from the Exa website.';

  @override
  String get providerPresetTavilyDescription =>
      'An AI-native search engine for real-time web search optimized for large language models.';

  @override
  String get providerPresetTavilyApiKeyHint =>
      'Get an API key from Tavily. It supports ?tavilyApiKey= or an Authorization: Bearer header.';

  @override
  String get providerPresetJinaDescription =>
      'A multimodal AI service for extracting web content, generating embeddings, and retrieving search results.';

  @override
  String get providerPresetJinaApiKeyHint =>
      'Get a Jina AI API key (Bearer token) from its website.';

  @override
  String get providerPresetFirecrawlDescription =>
      'A web crawling and extraction service that turns pages into clean Markdown or structured data.';

  @override
  String get providerPresetFirecrawlApiKeyHint =>
      'Get a Firecrawl API key, or try it without a key with the free tier limits.';

  @override
  String get providerPresetZhipuDescription =>
      'Zhipu AI’s web reader MCP service for fetching and understanding web pages.';

  @override
  String get providerPresetZhipuApiKeyHint =>
      'Get an API key (Bearer token) from the Zhipu AI Open Platform.';

  @override
  String get providerPresetBraveSearchDescription =>
      'A privacy-focused independent search engine with high-quality web results.';

  @override
  String get providerPresetBraveSearchApiKeyHint =>
      'Get an API key from the Brave Search website.';

  @override
  String get providerPresetBochaDescription =>
      'Bocha AI web search provides intelligent search results for Chinese-language pages.';

  @override
  String get providerPresetBochaApiKeyHint =>
      'Get an API key (Bearer token) from the Bocha AI Open Platform.';

  @override
  String get providerPresetQueritDescription =>
      'Querit AI search offers intelligent search and content discovery.';

  @override
  String get providerPresetQueritApiKeyHint =>
      'Get an API key (Bearer token) from the Querit website.';

  @override
  String get providerPresetSearxngDescription =>
      'A self-hosted metasearch engine that aggregates search sources with a focus on privacy.';

  @override
  String get providerPresetSearxngApiKeyHint =>
      'Set your SearXNG instance URL (for example, http://your-instance:8080); an API key is optional.';

  @override
  String ttsErrorSynthesisFailed(String details) {
    return 'TTS synthesis failed: $details';
  }

  @override
  String ttsErrorOriginalError(String details) {
    return '\nOriginal error: $details';
  }

  @override
  String get ttsErrorNetworkConnectionTimeout =>
      'Network connection timed out. Check your network or API address.';

  @override
  String get ttsErrorServerResponseTimeout =>
      'The server response timed out. Try again later.';

  @override
  String ttsErrorConnectionFailed(String details) {
    return 'Unable to connect to the server ($details)';
  }

  @override
  String ttsErrorWebConnectionGuidance(String details) {
    return 'Unable to connect to the server. Common causes in the web app: CORS restrictions or an incorrect API address. $details';
  }

  @override
  String ttsErrorApiResponse(String body, String status) {
    return 'API returned an error (HTTP $status$body)';
  }

  @override
  String ttsErrorConnectTimeout(String details) {
    return 'Connection timed out. Check your network$details';
  }

  @override
  String ttsErrorReceiveTimeout(String details) {
    return 'Receive timed out; the server is responding slowly$details';
  }

  @override
  String ttsErrorInvalidApiKey(String body, String details, String status) {
    return 'API key is invalid or permission denied (HTTP $status): $body$details';
  }

  @override
  String ttsErrorTooManyRequests(String details, String status) {
    return 'Too many requests; try again later (HTTP $status)$details';
  }

  @override
  String ttsErrorEndpointNotFound(String body, String details, String status) {
    return 'API endpoint not found (HTTP $status): $body\nCheck that the API base URL is correct$details';
  }

  @override
  String ttsErrorServerInternal(String body, String details, String status) {
    return 'Internal server error (HTTP $status): $body$details';
  }

  @override
  String ttsErrorServerResponse(String body, String details, String status) {
    return 'Server returned an error (HTTP $status): $body$details';
  }

  @override
  String ttsErrorRequestCancelled(String details) {
    return 'Request cancelled$details';
  }

  @override
  String ttsErrorWebNetworkGuidance(String details) {
    return 'Unable to connect to the server. Common causes in the web app: CORS restrictions or an incorrect API address. Check that the provider API address is correct and that the server allows cross-origin requests.$details';
  }

  @override
  String ttsErrorNetwork(String details) {
    return 'Network error: $details';
  }

  @override
  String get ttsErrorUnknownNetwork => 'Unknown network error';

  @override
  String get ttsErrorNoResponseBody => 'No response body';

  @override
  String ttsErrorStreamingSynthesisFailed(String details) {
    return 'Streaming synthesis failed: $details';
  }

  @override
  String get mermaidEditorTitle => 'Mermaid Chart Editor';

  @override
  String get mermaidEditorModeEdit => 'Edit';

  @override
  String get mermaidEditorModeSplit => 'Edit + Preview';

  @override
  String get mermaidEditorModePreview => 'Preview';

  @override
  String get mermaidEditorSwitchViewMode => 'Switch view mode';

  @override
  String get mermaidEditorSaveToTextStorage => 'Save to Text Storage';

  @override
  String get mermaidEditorEmptyChart =>
      'Chart content is empty and cannot be saved';

  @override
  String get mermaidEditorSaveChartTitle => 'Save chart';

  @override
  String get mermaidEditorSaveFolderGuidance =>
      'Choose or create a folder to save the .mmd chart file';

  @override
  String get mermaidEditorFileNameHint =>
      'Enter a filename (.mmd added automatically)';

  @override
  String get mermaidEditorEmptyFileName => 'Filename cannot be empty';

  @override
  String mermaidEditorSavedToTextStorage(String path) {
    return 'Saved to text storage: $path';
  }

  @override
  String mermaidEditorSaveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String get mermaidEditorSwapPreviewAndEditor =>
      'Swap preview and editor panels';

  @override
  String get mermaidEditorCodeLabel => 'Mermaid code';

  @override
  String get mermaidEditorCodeHint => 'Enter Mermaid code...';

  @override
  String get mermaidEditorSplitCodeLabel => 'Code';

  @override
  String sseConnectionFailedWithStatus(int statusCode, String statusText) {
    return 'SSE connection failed (HTTP $statusCode: $statusText)';
  }

  @override
  String sseConnectionFailedWithoutStatusText(int statusCode) {
    return 'SSE connection failed (HTTP $statusCode)';
  }

  @override
  String get sseConnectionUnavailable =>
      'SSE connection failed: unable to connect to server';

  @override
  String sseHttpRequestFailed(int statusCode, String statusText) {
    return 'HTTP request failed (HTTP $statusCode: $statusText)';
  }

  @override
  String get sseRequestFailed => 'Request failed';

  @override
  String get sseNetworkRequestFailed => 'Network request failed';

  @override
  String sseNetworkRequestFailedWithStatus(int statusCode, String statusText) {
    return 'Network request failed (HTTP $statusCode: $statusText)';
  }

  @override
  String sseNetworkRequestFailedWithoutStatusText(int statusCode) {
    return 'Network request failed (HTTP $statusCode)';
  }

  @override
  String get sseNetworkConnectionUnavailable =>
      'Network request failed: unable to connect to server';

  @override
  String get sseRequestCancelled => 'Request cancelled';

  @override
  String get startupSafetyTitle => 'Data safety protection';

  @override
  String get startupSafetyExportButton => 'Export data';

  @override
  String get startupSafetyExitButton => 'Exit app';

  @override
  String get startupSafetyUpdateButton => 'Update app';

  @override
  String get startupSafetyRollbackButton => 'Return to previous version';

  @override
  String get startupSafetyRollbackNoCandidate =>
      'No direct installer was found for the recorded version. Export your data and install that version manually.';

  @override
  String get startupSafetyRollbackRecommended =>
      'Recommended version recorded before the failed update';

  @override
  String get startupSafetyRollbackReleaseNotes => 'Release notes';

  @override
  String get startupSafetyRollbackNoReleaseNotes =>
      'No release notes are available.';

  @override
  String get startupSafetyRollbackConfirmTitle => 'Confirm version recovery';

  @override
  String startupSafetyRollbackConfirmMessage(String version) {
    return 'This will download and open version $version. Export your data first. The operating system may refuse to install an older build. Stroom will not bypass installer restrictions.';
  }

  @override
  String get startupSafetyRollbackContinue => 'Continue';

  @override
  String get startupSafetyUpdateAttemptUnavailable =>
      'The update attempt could not be recorded, so the installer was not started. Check storage permissions and try again.';

  @override
  String get startupSafetyCheckingUpdates => 'Checking for updates...';

  @override
  String get startupSafetyUpToDate => 'You\'re up to date';

  @override
  String startupSafetyNewerDataVersion(String version) {
    return 'This data was created by a newer version of the app ($version).\n\nThis app version cannot safely read the data. Install the latest version to continue. Your data has not been changed.';
  }

  @override
  String get startupSafetyStatusUnreadable =>
      'The data safety status could not be confirmed (the status marker could not be read or was invalid).\n\nTo avoid overwriting a possible frozen state, startup has been blocked without repairing data or migrating formats. First export your data file, then exit the app, repair the status marker, and try again.';

  @override
  String startupSafetyMigrationFailedNoChanges(String part) {
    return 'Data format migration failed ($part).\n\nTo protect your data, no changes were made. Return to the previous app version, or wait for a fixed version before upgrading.';
  }

  @override
  String startupSafetyMigrationFailedRestored(String part) {
    return 'Data format migration failed ($part).\n\nYour data was restored to its pre-migration state. To protect it, return to the previous app version, or wait for a fixed version before upgrading.';
  }

  @override
  String get startupSafetyDataCorrupted =>
      'Data is damaged and could not be repaired automatically.\n\nThe app has been frozen to prevent further damage. Export your data file, then import it manually or reinstall.';

  @override
  String get startupSafetyPreferencesUnavailable =>
      'The app could not read preferences required for startup checks, so startup has been blocked to protect your data.\n\nCheck storage space or permissions, then reopen the app.';

  @override
  String get startupSafetyValidationUnavailable =>
      'The app could not complete its startup data-safety check, so startup has been blocked to protect your data.\n\nCheck browser settings, then reopen the app.';

  @override
  String startupSafetyCheckFailed(String detail) {
    return 'Startup check failed: $detail';
  }

  @override
  String get startupSafetyStatusUnreadableAfterChecks =>
      'The data safety status could not be confirmed after startup checks (the status marker could not be read or was invalid).\n\nStartup has stopped to avoid making further data changes. Export your data file, exit the app, repair the status marker, and try again.';

  @override
  String get catCatchConnectionTimeout =>
      'Connection timed out. Check your network or server status.';

  @override
  String get catCatchSendTimeout => 'The request timed out while sending.';

  @override
  String get catCatchReceiveTimeout =>
      'The response timed out because the server is taking too long.';

  @override
  String get catCatchCannotConnect => 'Could not connect to the server.';

  @override
  String get catCatchConnectionError =>
      'Could not connect to the server. Check that the URL is correct.';

  @override
  String get catCatchBadCertificate =>
      'The server certificate could not be verified.';

  @override
  String catCatchBadResponse(int statusCode) {
    return 'The server returned an error (HTTP $statusCode)';
  }

  @override
  String get catCatchRequestCancelled => 'The request was cancelled.';

  @override
  String catCatchNetworkError(String message) {
    return 'Network error: $message';
  }

  @override
  String get catCatchUnknownError => 'Unknown error';

  @override
  String catCatchOriginalError(String message) {
    return 'Original error: $message';
  }

  @override
  String get catCatchWebDownloadHint =>
      'Web browsers cannot download media files directly.';

  @override
  String get catCatchWebInstallExtension =>
      'Install the CatCatch browser extension and try again.';

  @override
  String get catCatchWebAuthorAttribution =>
      'Author: 笨笨猫 (xifangczy). Free and open source.';

  @override
  String get catCatchWebOfficialWarning =>
      'Make sure it is the author’s version; avoid paid or imitation versions.';

  @override
  String get catCatchWebGitHubAddress =>
      'GitHub: https://github.com/xifangczy/cat-catch';

  @override
  String get catCatchLoginRequired =>
      'This feature requires a signed-in account. Sign in using the browser in the top-right corner.';

  @override
  String get catCatchNoUsableMedia =>
      'No usable media resource was found. Check the URL and make sure the website is reachable.';

  @override
  String get catCatchRedownloadFileMissing =>
      'The download failed because the downloaded file is missing.';

  @override
  String get catCatchRedownloadPathEmpty =>
      'The download failed because the downloaded file path is empty.';

  @override
  String get catCatchWebBrowserRequired =>
      'This page cannot expose its resources without a browser environment. Try using the feature on mobile or desktop, or paste a direct video or audio file URL.';

  @override
  String get catCatchPlaylistNoSegments =>
      'The playlist has no downloadable segments.';

  @override
  String get catCatchDownloadedSourceMissing =>
      'The downloaded source file is missing. Please download it again.';

  @override
  String get appLogPageTitle => 'Application logs';

  @override
  String get appLogRefresh => 'Refresh';

  @override
  String get appLogCleanupOldLogs => 'Clean up old logs';

  @override
  String get appLogCleanupDone => 'Old logs were cleaned up';

  @override
  String appLogRetentionNotice(int days) {
    return 'Log retention: Only the most recent $days days are kept. Logs older than $days days are cleaned automatically.';
  }

  @override
  String get appLogWebUnsupported => 'Local logs are not supported on web';

  @override
  String get appLogNoFiles => 'No log files yet';

  @override
  String appLogAutoRefresh(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Refreshing automatically (attempts $count)...',
      one: 'Refreshing automatically (attempt $count)...',
    );
    return '$_temp0';
  }

  @override
  String get appLogWillBeCreated =>
      'Logs are generated while the app is running';

  @override
  String get appLogExport => 'Export';

  @override
  String get appLogDelete => 'Delete';

  @override
  String get appLogDeleteUnconfirmed => 'Deletion could not be confirmed.';

  @override
  String get appLogConfirmDeleteTitle => 'Confirm deletion';

  @override
  String appLogConfirmDeleteMessage(String fileName) {
    return 'Delete log file \"$fileName\"?';
  }

  @override
  String get appLogCancel => 'Cancel';

  @override
  String appLogLoadFilesError(Object error) {
    return 'Failed to load log file list: $error';
  }

  @override
  String appLogReadFileUnreadable(String fileName) {
    return 'Log file \"$fileName\" exists but could not be read; it may be corrupted';
  }

  @override
  String appLogReadFileMissing(String fileName) {
    return 'Log file \"$fileName\" was not found; it may have been cleaned up';
  }

  @override
  String appLogReadFileError(Object error) {
    return 'Failed to read log file: $error';
  }

  @override
  String appLogDeleteDone(String fileName) {
    return 'Deleted: $fileName';
  }

  @override
  String appLogDeleteError(Object error) {
    return 'Delete failed: $error';
  }

  @override
  String appLogExportMissing(String fileName) {
    return 'Log file \"$fileName\" was not found';
  }

  @override
  String appLogPathCopied(String filePath) {
    return 'Path copied: $filePath';
  }

  @override
  String appLogExportError(Object error) {
    return 'Export failed: $error';
  }

  @override
  String appLogLineCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lines',
      one: '$count line',
    );
    return '$_temp0';
  }

  @override
  String get appLogCopyAll => 'Copy all';

  @override
  String get appLogStructuredView => 'Structured view';

  @override
  String get appLogRawView => 'Raw view';

  @override
  String appLogCopyError(Object error) {
    return 'Copy failed: $error';
  }

  @override
  String get appLogCopyDone => 'Copied all log content';

  @override
  String get appLogSettings => 'Log settings';

  @override
  String get appLogSettingsTitle => 'Application log settings';

  @override
  String appLogStorageUsage(int count, String size) {
    return '$count files · $size used';
  }

  @override
  String get appLogRetentionDays => 'Keep logs for';

  @override
  String appLogDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '# days',
      one: '# day',
    );
    return '$_temp0';
  }

  @override
  String get appLogMinimumLevel => 'Minimum detail level';

  @override
  String get appLogStorageLimit => 'Maximum log storage';

  @override
  String get appLogUnlimited => 'Unlimited';

  @override
  String get appLogSettingsHelp =>
      'Older logs and logs over the storage limit are removed automatically. The current hourly file is kept.';

  @override
  String get appLogSettingsSaved => 'Log settings saved';

  @override
  String appLogSettingsError(Object error) {
    return 'Could not save log settings: $error';
  }

  @override
  String get appLogSave => 'Save';

  @override
  String get appLogLevelDebug => 'Debug · most detail';

  @override
  String get appLogLevelInfo => 'Info';

  @override
  String get appLogLevelWarning => 'Warning';

  @override
  String get appLogLevelError => 'Error';

  @override
  String get appLogFilter => 'Filter log entries';

  @override
  String get appLogSearch => 'Keyword';

  @override
  String get appLogSource => 'Source';

  @override
  String get appLogLevel => 'Level';

  @override
  String get appLogAnyLevel => 'Any level';

  @override
  String get appLogFromTime => 'From';

  @override
  String get appLogUntilTime => 'Until';

  @override
  String get appLogClearFilters => 'Clear filters';

  @override
  String get appLogNoMatches => 'No entries match these filters';

  @override
  String appLogFilteredLineCount(int visible, int total) {
    return '$visible of $total lines';
  }

  @override
  String get iosContinuedTaskTitle => 'Background task';

  @override
  String get mermaidCatalogTypeFlowchart => 'Flowchart';

  @override
  String get mermaidCatalogDescriptionFlowchart =>
      'Flowchart — show steps, branches, and loops';

  @override
  String get mermaidCatalogTypeSequenceDiagram => 'Sequence diagram';

  @override
  String get mermaidCatalogDescriptionSequenceDiagram =>
      'Sequence diagram — show interactions between participants';

  @override
  String get mermaidCatalogTypeClassDiagram => 'Class diagram';

  @override
  String get mermaidCatalogDescriptionClassDiagram =>
      'Class diagram — show relationships between class attributes and methods';

  @override
  String get mermaidCatalogTypeStateDiagram => 'State diagram';

  @override
  String get mermaidCatalogDescriptionStateDiagram =>
      'State diagram — show state transitions';

  @override
  String get mermaidCatalogTypeErDiagram => 'ER diagram';

  @override
  String get mermaidCatalogDescriptionErDiagram =>
      'ER diagram — show entity relationships';

  @override
  String get mermaidCatalogTypeGantt => 'Gantt chart';

  @override
  String get mermaidCatalogDescriptionGantt =>
      'Gantt chart — show a project timeline';

  @override
  String get mermaidCatalogTypePie => 'Pie chart';

  @override
  String get mermaidCatalogDescriptionPie =>
      'Pie chart — show proportional data';

  @override
  String get mermaidCatalogTypeJourney => 'User journey';

  @override
  String get mermaidCatalogDescriptionJourney =>
      'User journey — show a user experience flow';

  @override
  String get mermaidCatalogTypeGitGraph => 'Git graph';

  @override
  String get mermaidCatalogDescriptionGitGraph =>
      'Git graph — show branches and commits';

  @override
  String get mermaidCatalogTypeMindmap => 'Mind map';

  @override
  String get mermaidCatalogDescriptionMindmap => 'Mind map — show a hierarchy';

  @override
  String get mermaidCatalogTypeTimeline => 'Timeline';

  @override
  String get mermaidCatalogDescriptionTimeline =>
      'Timeline — show events in chronological order';

  @override
  String get mermaidCatalogTypeBlock => 'Block diagram';

  @override
  String get mermaidCatalogDescriptionBlock =>
      'Block diagram — show block layout and relationships';

  @override
  String get mermaidCatalogTypeRequirement => 'Requirement diagram';

  @override
  String get mermaidCatalogDescriptionRequirement =>
      'Requirement diagram — show requirements and implementation relationships';

  @override
  String get mermaidCatalogTemplateFlowchart =>
      'graph TD\n  A[Start]\n  B[Process step]\n  C<MERMAID_OPEN_BRACE>Condition<MERMAID_CLOSE_BRACE>\n  D[End]\n\n  A --> B\n  B --> C\n  C -->|Yes| D\n  C -->|No| B';

  @override
  String get mermaidCatalogTemplateSequenceDiagram =>
      'sequenceDiagram\n  participant \"User\" as 用户\n  participant \"System\" as 系统\n  participant \"Database\" as 数据库\n\n  用户->>系统: Send request\n  系统->>数据库: Query data\n  数据库-->>系统: Return result\n  系统-->>用户: Show result';

  @override
  String get mermaidCatalogTemplateClassDiagram =>
      'classDiagram\n  class Person <MERMAID_OPEN_BRACE>\n    +String name\n    +int age\n    +getName() String\n    +setName(String name) void\n  <MERMAID_CLOSE_BRACE>\n  class Student <MERMAID_OPEN_BRACE>\n    +String studentId\n    +study() void\n  <MERMAID_CLOSE_BRACE>\n  class Teacher <MERMAID_OPEN_BRACE>\n    +String teacherId\n    +teach() void\n  <MERMAID_CLOSE_BRACE>\n  Student --|> Person\n  Teacher --|> Person';

  @override
  String get mermaidCatalogTemplateStateDiagram =>
      'stateDiagram-v2\n  state \"Pending\" as 待处理\n  state \"Processing\" as 处理中\n  state \"Completed\" as 已完成\n  state \"Failed\" as 失败\n  [*] --> 待处理\n  待处理 --> 处理中\n  处理中 --> 已完成\n  处理中 --> 失败\n  失败 --> 待处理\n  已完成 --> [*]';

  @override
  String get mermaidCatalogTemplateErDiagram =>
      'erDiagram\n  CUSTOMER ||--o<MERMAID_OPEN_BRACE> ORDER : places\n  ORDER ||--|<MERMAID_OPEN_BRACE> ORDER_ITEM : contains\n  PRODUCT ||--o<MERMAID_OPEN_BRACE> ORDER_ITEM : includes\n  CUSTOMER <MERMAID_OPEN_BRACE>\n    int id PK\n    string name\n    string email\n  <MERMAID_CLOSE_BRACE>\n  ORDER <MERMAID_OPEN_BRACE>\n    int id PK\n    int customer_id FK\n    date order_date\n  <MERMAID_CLOSE_BRACE>\n  PRODUCT <MERMAID_OPEN_BRACE>\n    int id PK\n    string name\n    float price\n  <MERMAID_CLOSE_BRACE>';

  @override
  String get mermaidCatalogTemplateGantt =>
      'gantt\n  title Project Gantt chart\n  dateFormat  YYYY-MM-DD\n  axisFormat  %m/%d\n\n  section Requirements\n  Requirements analysis :a1, 2024-01-01, 14d\n  Prototype design     :a2, after a1, 10d\n\n  section Development\n  Frontend development  :b1, after a2, 20d\n  Backend development  :b2, after a2, 20d\n  API integration      :b3, after b1, 7d\n\n  section Testing\n  Feature testing      :c1, after b3, 10d\n  Deployment           :c2, after c1, 3d';

  @override
  String get mermaidCatalogTemplatePie =>
      'pie showData\n  title Data distribution\n  \"Category A\" : 40\n  \"Category B\" : 25\n  \"Category C\" : 20\n  \"Category D\" : 15';

  @override
  String get mermaidCatalogTemplateJourney =>
      'journey\n  title User registration\n  section Sign-up\n    Open sign-up page: 5: User\n    Enter information: 3: User\n    Submit request: 4: User\n  section Verification\n    Receive code: 3: System\n    Enter code: 4: User\n    Verification succeeds: 5: System, User';

  @override
  String get mermaidCatalogTemplateGitGraph =>
      'gitGraph\n  commit id: \"初始提交\"\n  commit id: \"添加功能A\"\n  branch develop\n  checkout develop\n  commit id: \"开发新功能\"\n  commit id: \"修复bug\"\n  checkout main\n  merge develop\n  commit id: \"发布v1.0\"';

  @override
  String get mermaidCatalogTemplateMindmap =>
      'mindmap\n  root((Project management))\n    Requirements\n      Functional\n      Non-functional\n    Development\n      Frontend\n      Backend\n    Testing\n      Unit tests\n      Integration tests\n    Deployment\n      Test environment\n      Production environment';

  @override
  String get mermaidCatalogTemplateTimeline =>
      'timeline\n  title Project milestones\n  2024-Q1 : Requirements research : Plan confirmed\n  2024-Q2 : Development : Features implemented\n  2024-Q3 : Testing : Bug fixes : Performance tuning\n  2024-Q4 : Deployment : Operations and maintenance';

  @override
  String get mermaidCatalogTemplateBlock =>
      'block-beta\n  columns 3\n  A[\"Requirements\"] B[\"Development\"] C[\"Testing\"]\n  D[\"Deployment\"] E[\"Operations\"] F[\"Monitoring\"]\n  A --> B\n  B --> C\n  C --> D\n  D --> E\n  E --> F';

  @override
  String get mermaidCatalogTemplateRequirement =>
      'requirementDiagram\n  requirement 用户登录 <MERMAID_OPEN_BRACE>\n    id: 1\n    text: A user can sign in with an account and password\n    risk: medium\n    verifyMethod: test\n  <MERMAID_CLOSE_BRACE>\n  element 登录页面 <MERMAID_OPEN_BRACE>\n    type: UI\n  <MERMAID_CLOSE_BRACE>\n  element 认证服务 <MERMAID_OPEN_BRACE>\n    type: Service\n  <MERMAID_CLOSE_BRACE>\n  登录页面 - satisfies -> 用户登录\n  认证服务 - verifies -> 用户登录';

  @override
  String get mermaidCatalogDefaultFileName => 'My chart';

  @override
  String get mermaidCatalogActionAddNode => 'Add node';

  @override
  String get mermaidCatalogActionAddDecision => 'Add decision';

  @override
  String get mermaidCatalogActionAddEdge => 'Add edge';

  @override
  String get mermaidCatalogActionAddSubgraph => 'Add subgraph';

  @override
  String get mermaidCatalogActionAddParticipant => 'Add participant';

  @override
  String get mermaidCatalogActionAddRequest => 'Add request';

  @override
  String get mermaidCatalogActionAddResponse => 'Add response';

  @override
  String get mermaidCatalogActionAddNote => 'Add note';

  @override
  String get mermaidCatalogActionAddClass => 'Add class';

  @override
  String get mermaidCatalogActionAddInheritance => 'Add inheritance';

  @override
  String get mermaidCatalogActionAddRelationship => 'Add relationship';

  @override
  String get mermaidCatalogActionAddAggregation => 'Add aggregation';

  @override
  String get mermaidCatalogActionAddState => 'Add state';

  @override
  String get mermaidCatalogActionAddTransition => 'Add transition';

  @override
  String get mermaidCatalogActionAddStart => 'Add start';

  @override
  String get mermaidCatalogActionAddEnd => 'Add end';

  @override
  String get mermaidCatalogActionAddEntity => 'Add entity';

  @override
  String get mermaidCatalogActionAddOneToMany => 'Add one-to-many';

  @override
  String get mermaidCatalogActionAddManyToMany => 'Add many-to-many';

  @override
  String get mermaidCatalogActionAddOneToOne => 'Add one-to-one';

  @override
  String get mermaidCatalogActionAddPhase => 'Add phase';

  @override
  String get mermaidCatalogActionAddTask => 'Add task';

  @override
  String get mermaidCatalogActionAddDependentTask => 'Add dependent task';

  @override
  String get mermaidCatalogActionAddMilestone => 'Add milestone';

  @override
  String get mermaidCatalogActionAddCategory => 'Add category';

  @override
  String get mermaidCatalogActionAddTitle => 'Add title';

  @override
  String get mermaidCatalogActionAddSystemTask => 'Add system task';

  @override
  String get mermaidCatalogActionAddMultiPersonTask => 'Add multi-person task';

  @override
  String get mermaidCatalogActionAddCommit => 'Add commit';

  @override
  String get mermaidCatalogActionCreateBranch => 'Create branch';

  @override
  String get mermaidCatalogActionSwitchBranch => 'Switch branch';

  @override
  String get mermaidCatalogActionMergeBranch => 'Merge branch';

  @override
  String get mermaidCatalogActionAddBranch => 'Add branch';

  @override
  String get mermaidCatalogActionAddChildBranch => 'Add child branch';

  @override
  String get mermaidCatalogActionAddTopic => 'Add topic';

  @override
  String get mermaidCatalogActionAddPeriod => 'Add period';

  @override
  String get mermaidCatalogActionAddBlock => 'Add block';

  @override
  String get mermaidCatalogActionAddColumns => 'Add columns';

  @override
  String get mermaidCatalogActionAddConnection => 'Add connection';

  @override
  String get mermaidCatalogActionAddChildBlock => 'Add child block';

  @override
  String get mermaidCatalogActionAddRequirement => 'Add requirement';

  @override
  String get mermaidCatalogActionAddElement => 'Add element';

  @override
  String get mermaidCatalogActionAddVerification => 'Add verification';

  @override
  String get mermaidCatalogGanttDependencyBaseTask => 'Dependency base task';

  @override
  String get mermaidCatalogGanttDependentTaskName => 'Follow-up task';

  @override
  String get startupMigrationTitle => 'Data format upgrade complete';

  @override
  String get startupMigrationBody =>
      'Your data has been migrated to the new format. Restart the app to use the updated version.';

  @override
  String get startupMigrationExit => 'Exit app';

  @override
  String get startupMigrationRestart => 'Restart now';

  @override
  String get startupRecoveryTitle => 'App startup error';

  @override
  String get startupRecoveryFallbackMessage =>
      'A data format issue was encountered during startup and repaired automatically. Please try again.';

  @override
  String get startupRecoveryRetry => 'Retry';

  @override
  String asrFailureDiagnosticFormat(
    Object category,
    Object stage,
    Object chunk,
    Object message,
  ) {
    return 'ASR $category at $stage$chunk: $message';
  }

  @override
  String asrFailureChunkPosition(Object index, Object count) {
    return ', chunk $index/$count';
  }

  @override
  String asrFailureRequestFailed(Object detail) {
    return 'Request failed: $detail';
  }

  @override
  String asrChunkAllFailed(Object count) {
    return 'Chunked transcription failed ($count chunks, none succeeded)';
  }

  @override
  String asrChunkIncomplete(Object succeeded, Object count) {
    return 'Chunked transcription is incomplete ($succeeded/$count chunks succeeded)';
  }

  @override
  String asrChunkSucceeded(Object detail) {
    return 'Succeeded: $detail';
  }

  @override
  String asrChunkFailed(Object detail) {
    return 'Failed: $detail';
  }

  @override
  String asrChunkUncertain(Object detail) {
    return 'Outcome uncertain: $detail';
  }

  @override
  String asrChunkDetails(
    Object index,
    Object start,
    Object end,
    Object status,
  ) {
    return 'Chunk $index ($start–${end}s) $status';
  }

  @override
  String asrChunkCheckpointFailure(Object detail) {
    return 'Saving chunk status failed: $detail';
  }

  @override
  String get asrChunkUncertainGuidance =>
      'Request outcome is uncertain. Retrying has stopped to avoid duplicate submissions. Select the audio again to create a new task.';

  @override
  String asrRetryAudioLost(Object audioName) {
    return 'The original audio file was lost. Select the audio again to retry: $audioName';
  }

  @override
  String asrRetryAudioCorrupt(Object audioName) {
    return 'The original audio file is corrupted. Select the audio again to retry: $audioName';
  }

  @override
  String asrFailureChunkIndex(Object index) {
    return ', chunk $index';
  }

  @override
  String get asrChunkDetailsSeparator => '; ';

  @override
  String asrRecognitionFailed(Object detail) {
    return 'ASR recognition failed: $detail';
  }

  @override
  String get asrFailureCategoryAuthentication => 'authentication';

  @override
  String get asrFailureCategoryRateLimit => 'rate limit';

  @override
  String get asrFailureCategorySizeLimit => 'size limit';

  @override
  String get asrFailureCategoryNetwork => 'network';

  @override
  String get asrFailureCategoryResponseParsing => 'response parsing';

  @override
  String get asrFailureCategoryLocalProcessing => 'local processing';

  @override
  String get asrFailureCategoryProvider => 'provider';

  @override
  String get asrFailureCategoryUnknown => 'unknown';

  @override
  String get asrFailureStagePreprocessing => 'preprocessing';

  @override
  String get asrFailureStageEncoding => 'encoding';

  @override
  String get asrFailureStageValidation => 'validation';

  @override
  String get asrFailureStageRequest => 'request';

  @override
  String get asrFailureStageUploading => 'uploading';

  @override
  String get asrFailureStageWaiting => 'waiting';

  @override
  String get asrFailureStageReceiving => 'receiving';

  @override
  String get asrFailureStageResponse => 'response';

  @override
  String get asrFailureStageParsing => 'parsing';

  @override
  String get asrFailureStageStorage => 'storage';

  @override
  String get chatMissingProvider => 'Please configure a chat provider first';

  @override
  String anthropicStreamApiError(Object detail) {
    return 'Anthropic API error: $detail';
  }

  @override
  String get anthropicStreamUnknownError => 'Unknown error';

  @override
  String chatHttpRequestFailed(Object statusCode, Object detail) {
    return 'API request failed (HTTP $statusCode): $detail';
  }

  @override
  String get fileUploadApiKeyMissing =>
      'API key is not configured; file upload is unavailable';

  @override
  String get fileUploadApiUrlMissing =>
      'API URL is not configured; file upload is unavailable';

  @override
  String get fileUploadContentEmpty => 'File content is empty';

  @override
  String get fileUploadFilenameEmpty => 'File name is empty';

  @override
  String get fileUploadMimeTypeEmpty => 'MIME type is empty';

  @override
  String get fileUploadPurposeEmpty => 'Upload purpose is empty';

  @override
  String get fileUploadCanceled => 'File upload was canceled';

  @override
  String get fileUploadCreateMissingId =>
      'Upload creation failed: response is missing upload id';

  @override
  String get fileUploadPartMissingId =>
      'Part upload failed: response is missing part id';

  @override
  String get fileUploadCompleteMissingFile =>
      'Upload completion failed: response is missing file object';

  @override
  String get fileUploadMissingFileId =>
      'File upload failed: response is missing file id';

  @override
  String fileUploadRequestFailedStatus(Object statusCode, Object detail) {
    return 'File upload request failed (HTTP $statusCode): $detail';
  }

  @override
  String fileUploadRequestFailed(Object detail) {
    return 'File upload request failed: $detail';
  }

  @override
  String get chatApiKeyNotConfigured => 'API key is not configured';

  @override
  String chatStreamError(Object detail) {
    return 'API stream error: $detail';
  }

  @override
  String get chatChoicesMissing => 'API response has no choices';

  @override
  String get chatContentBlocksMissing => 'API response has no content blocks';

  @override
  String get chatResponseContentEmpty => 'API response content is empty';

  @override
  String chatRequestFailed(Object detail) {
    return 'Request failed: $detail';
  }

  @override
  String get startupTagline => 'Your learning assistant';

  @override
  String get startupProgressDataSafety => 'Checking data safety...';

  @override
  String get startupProgressFormatVersion => 'Checking data format version...';

  @override
  String get startupProgressDataFormat => 'Validating data formats...';

  @override
  String get startupProgressDataIntegrity => 'Checking data integrity...';

  @override
  String get startupProgressResults => 'Processing check results...';

  @override
  String startupProgressCompleteWithWarnings(Object warning) {
    return 'Startup complete (note: $warning)';
  }

  @override
  String get startupProgressCompleteAfterMigration =>
      'Data checks complete. Preparing to start the app.';

  @override
  String get startupProgressReady => 'Preparing to start the app.';

  @override
  String startupWarningErrorCount(Object count) {
    return 'Found $count data issue(s):';
  }

  @override
  String startupWarningWarningCount(Object count) {
    return '$count warning(s):';
  }

  @override
  String get startupIssueProviderEntriesInvalid =>
      'Provider entries have an invalid format: expected a JSON array.';

  @override
  String startupIssueProviderEntryInvalid(Object index) {
    return 'Provider entry $index is null or has an invalid type.';
  }

  @override
  String startupIssueProviderIdMissing(Object index) {
    return 'Provider entry $index is missing an ID or has an empty ID.';
  }

  @override
  String startupIssueProviderTypeMissing(Object index) {
    return 'Provider entry $index is missing a type or has an empty type.';
  }

  @override
  String startupIssueProviderNameMissing(Object index) {
    return 'Provider entry $index is missing a name or has an empty name.';
  }

  @override
  String startupIssueProviderListInvalid(Object index, Object field) {
    return 'Provider entry $index field $field is not a valid list.';
  }

  @override
  String startupIssueProviderNestedItemInvalid(Object index, Object field) {
    return 'Provider entry $index, $field contains an invalid item that may cause a parsing failure.';
  }

  @override
  String get startupIssueConversationsInvalid =>
      'Conversations have an invalid format: expected a JSON array.';

  @override
  String startupIssueConversationInvalid(Object index) {
    return 'Conversation $index is null or has an invalid type.';
  }

  @override
  String startupIssueConversationIdMissing(Object index) {
    return 'Conversation $index is missing an ID.';
  }

  @override
  String startupIssueConversationMessagesMissing(Object index) {
    return 'Conversation $index is missing its messages field.';
  }

  @override
  String startupIssueConversationMessagesInvalid(Object index) {
    return 'Conversation $index messages field is not a valid list.';
  }

  @override
  String startupIssueUnknownProviderType(Object index, Object type) {
    return 'Provider entry $index uses unknown provider type \"$type\" and may not work correctly.';
  }

  @override
  String get startupErrorTitle => 'App startup failed';

  @override
  String startupErrorDetails(Object error) {
    return 'Error: $error';
  }

  @override
  String get renderErrorTitle => 'Interface rendering error';

  @override
  String get renderErrorDebugTitle => 'Interface rendering error (Debug mode)';

  @override
  String get renderErrorRestartMessage => 'Please try restarting the app.';

  @override
  String get batchDlgFileName => 'File name';

  @override
  String get batchDlgFolderName => 'Folder name';

  @override
  String get batchDlgFileNameConflict =>
      'Another file in this folder has the same name';

  @override
  String get batchDlgFolderNameConflict =>
      'A folder with the same name already exists at the target location';

  @override
  String get batchDlgFolderNameSwapConflict =>
      'Folder names cannot be exchanged in the same batch';

  @override
  String get batchDlgControlCharacterError =>
      'Name cannot contain control characters';

  @override
  String get batchDlgNameWhitespaceError =>
      'Name cannot begin or end with whitespace; use the whitespace cleanup rule';

  @override
  String batchDlgNameEmpty(String kind) {
    return '$kind cannot be empty';
  }

  @override
  String batchDlgNameTrailingWhitespace(String kind) {
    return '$kind cannot end with whitespace';
  }

  @override
  String batchDlgNameTooLong(String kind, String count) {
    return '$kind cannot exceed $count characters';
  }

  @override
  String batchDlgNameIllegalCharacters(String kind) {
    return '$kind cannot contain Windows-invalid characters';
  }

  @override
  String batchDlgNameTrailingDot(String kind) {
    return '$kind cannot end with a period';
  }

  @override
  String batchDlgNameReserved(String kind) {
    return '$kind cannot use a reserved Windows name';
  }

  @override
  String get batchDlgIntermediateNameTooLong =>
      'An intermediate name is too long; adjust the rules';

  @override
  String batchDlgTemplateMissingDate(String date) {
    return 'This item has no $date date; adjust the template';
  }

  @override
  String get batchDlgCreatedDate => 'creation';

  @override
  String get batchDlgModifiedDate => 'modification';

  @override
  String get connectivityTestHttpSuccess => 'HTTP tool request succeeded';

  @override
  String get connectivityTestHttpFailure => 'HTTP tool request failed';

  @override
  String get connectivityTestInvalidMcpConfig => 'Invalid MCP configuration';

  @override
  String get connectivityTestMissingTransport =>
      'A valid transport type configuration is missing.';

  @override
  String get connectivityTestStdioUnsupported =>
      'stdio is not supported on this platform';

  @override
  String get connectivityTestStdioDesktopOnly =>
      'stdio MCP requires starting a local process. Test it in the Stroom desktop app.';

  @override
  String get connectivityTestInvalidContent => 'Invalid test content';

  @override
  String get connectivityTestMethodMustBeString => 'method must be a string.';

  @override
  String get connectivityTestUnsupportedMethod => 'Unsupported test method';

  @override
  String get connectivityTestReadOnlyMethodOnly =>
      'To avoid writing remote business data, MCP connectivity tests only allow the read-only tools/list method.';

  @override
  String get connectivityTestParamsMustBeObject =>
      'params must be a JSON object.';

  @override
  String get connectivityTestMcpConnectionFailed =>
      'Could not connect to the MCP service';

  @override
  String get connectivityTestCheckConnectionSettings =>
      'Check the address, authentication, and network, or view the app log for connection details.';

  @override
  String get connectivityTestRemainingToolsOmitted =>
      '; remaining tools omitted';

  @override
  String get connectivityTestMcpSuccess => 'MCP connectivity test succeeded';

  @override
  String connectivityTestToolNames(Object names) {
    return ': $names';
  }

  @override
  String connectivityTestMcpSuccessDetails(
    int count,
    String names,
    String suffix,
  ) {
    return 'Connection and tools/list request succeeded; found $count tools$names$suffix.';
  }

  @override
  String get connectivityTestTodoMutationBlocked =>
      'Test parameters would modify todo data';

  @override
  String get connectivityTestTodoReadOnly =>
      'To protect the current session todo list, omit todos or set it to null in connectivity tests.';

  @override
  String get connectivityTestUnknownBuiltin => 'Unknown built-in tool';

  @override
  String connectivityTestBuiltinExecutorMissing(String toolName) {
    return 'No test executor found for tool \"$toolName\".';
  }

  @override
  String get connectivityTestBuiltinSuccess => 'Built-in tool test succeeded';

  @override
  String get connectivityTestBuiltinFailure => 'Built-in tool test failed';

  @override
  String get connectivityTestTopLevelObjectRequired =>
      'Test content must be a top-level JSON object.';

  @override
  String get connectivityTestRequestTimeout =>
      'Request timed out. Check the service response and network.';

  @override
  String connectivityTestMcpRequestTimeout(String method) {
    return 'MCP request timed out: $method';
  }

  @override
  String get connectivityTestResultTruncated => '… (result truncated)';

  @override
  String get toolResultWebSearchEmptyQuery =>
      'Error: The search query cannot be empty.';

  @override
  String toolResultWebSearchInvalidSource(Object source) {
    return 'Error: Unsupported search engine \"$source\". Supported values: google, bing, baidu.';
  }

  @override
  String toolResultWebSearchFallback(
    Object preferred,
    Object reason,
    Object fallback,
  ) {
    return 'The preferred engine $preferred $reason; switched to $fallback.';
  }

  @override
  String get toolResultWebSearchNotFound =>
      'No relevant search results were found.';

  @override
  String toolResultWebSearchNotFoundFrom(Object sources) {
    return 'No relevant search results were found ($sources explicitly returned no results).';
  }

  @override
  String toolResultWebSearchIncomplete(Object sources, Object failures) {
    return 'Search incomplete: $sources explicitly returned no results; other engines were unavailable or returned pages that could not be parsed: $failures';
  }

  @override
  String toolResultWebSearchUnavailable(Object failures) {
    return 'Error: All search engines are unavailable. $failures';
  }

  @override
  String toolResultWebSearchResultsHeader(Object source) {
    return 'Search results from $source:';
  }

  @override
  String get toolResultWebSearchLinkLabel => 'Link';

  @override
  String get toolResultWebSearchSummaryLabel => 'Summary';

  @override
  String get toolResultWebSearchEmptyResults =>
      'No relevant search results were found.';

  @override
  String get toolResultTodoInvalid =>
      'Error: The todos parameter must be an array (omit it or pass null to read the todo list).';

  @override
  String get toolResultTodoEmpty => 'There are no todo items yet.';

  @override
  String toolResultTodoCount(Object count) {
    return 'Active todo items: $count';
  }

  @override
  String toolResultMcpReconnectFailed(Object server) {
    return 'Error: Could not reconnect to MCP server \"$server\".';
  }

  @override
  String toolResultMcpUnavailable(Object server) {
    return 'Error: MCP server \"$server\" is currently unavailable.';
  }

  @override
  String toolResultMcpNoTools(Object server) {
    return 'Error: MCP server \"$server\" failed to connect or returned no tools. Check the server configuration.';
  }

  @override
  String toolResultMcpAliasedName(Object tool, Object alias) {
    return 'Real tool \"$tool\" is published under the call name \"$alias\" on this server.';
  }

  @override
  String toolResultMcpDuplicateNames(Object tool, Object routes) {
    return 'Tool \"$tool\" is provided by multiple MCP servers; use the matching call name: $routes.';
  }

  @override
  String toolResultMcpAliasedConflict(Object tool) {
    return 'Error: Real tool \"$tool\" has a name conflict. Use one of the call names listed above.';
  }

  @override
  String toolResultMcpMissingTool(Object server, Object tool) {
    return 'Error: MCP server \"$server\" has no tool named \"$tool\".';
  }

  @override
  String toolResultMcpAvailableTools(Object tools) {
    return 'Tools available on this server: $tools. Use these names instead.';
  }

  @override
  String toolResultMcpAliasConflict(Object tool, Object routes) {
    return 'Error: MCP tool \"$tool\" currently has a conflicting alias. Use the matching call name: $routes.';
  }

  @override
  String toolResultToolDisabled(Object tool) {
    return 'Error: Tool \"$tool\" is disabled.';
  }

  @override
  String toolResultToolUnknown(Object tool) {
    return 'Error: Unknown tool \"$tool\"';
  }

  @override
  String get toolResultWebSearchFallbackNoResults => 'returned no results';

  @override
  String get toolResultWebSearchFallbackUnavailable =>
      'is temporarily unavailable';

  @override
  String toolResultMcpServerRoute(Object server) {
    return '(MCP server $server)';
  }

  @override
  String get toolResultWebSearchUnparsedResults =>
      'returned a page that could not be parsed';

  @override
  String get toolResultSearchTitleLabel => 'Title';

  @override
  String get toolResultSearchContentLabel => 'Content';

  @override
  String toolResultHttpApiKeyMissing(Object provider) {
    return 'Error: $provider API key is not configured. Configure it in settings.';
  }

  @override
  String toolResultHttpUrlMissing(Object provider) {
    return 'Error: $provider instance URL is not configured. Configure it in settings.';
  }

  @override
  String toolResultHttpRequestFailedStatus(Object provider, Object statusCode) {
    return 'Error: $provider request failed (HTTP $statusCode)';
  }

  @override
  String toolResultHttpRequestFailed(Object provider, Object detail) {
    return 'Error: $provider request failed: $detail';
  }

  @override
  String toolResultHttpUnknownTool(Object provider) {
    return 'Error: Unknown HTTP tool \"$provider\"';
  }

  @override
  String toolResultMcpNotConnected(Object server) {
    return 'Error: MCP server \"$server\" is not connected.';
  }

  @override
  String toolResultMcpNoResponse(Object tool) {
    return 'Error: No response from MCP tool \"$tool\".';
  }

  @override
  String toolResultMcpCallFailed(Object detail) {
    return 'Error: $detail';
  }

  @override
  String get httpToolBraveDescription =>
      'Search the web with the Brave Search API. Requires an API key.';

  @override
  String get httpToolBochaDescription =>
      'Search the web with the Bocha AI Search API. Requires an API key.';

  @override
  String get httpToolQueritDescription =>
      'Search the web with Querit Search. Requires an API key.';

  @override
  String get httpToolSearxngDescription =>
      'A privacy-focused, self-hosted metasearch engine that aggregates search sources. Requires an instance URL.';

  @override
  String get httpToolSearchQueryDescription => 'Search terms.';

  @override
  String get httpToolSearchCountDescription => 'Number of results to return.';

  @override
  String get httpToolSearchCountMax20Description =>
      'Number of results to return (maximum 20).';

  @override
  String backupRestoreApkgImportSummary(int decks, int notes, int cards) {
    return 'Imported $decks decks, $notes notes, and $cards cards';
  }

  @override
  String backupRestoreApkgFileNotFound(String path) {
    return 'The selected .apkg file could not be found: $path';
  }

  @override
  String get backupRestoreApkgInvalidArchive =>
      'The selected .apkg file is damaged or is not a valid archive.';

  @override
  String get backupRestoreApkgCollectionMissing =>
      'The .apkg file does not contain collection.anki2.';

  @override
  String backupRestoreApkgTargetMissing(String path) {
    return 'Open Anki flashcards before importing or exporting a deck: $path';
  }

  @override
  String get backupRestoreApkgDatabaseCorrupt =>
      'The Anki collection database is damaged.';

  @override
  String backupRestoreApkgLocalFileFailure(String path) {
    return 'Could not access the local Anki file: $path';
  }

  @override
  String backupRestoreApkgUnexpectedError(String path) {
    return 'The .apkg operation failed while accessing this path: $path';
  }

  @override
  String get backupRestoreApkgOperationFailed =>
      'The .apkg operation failed because the file or database could not be read.';

  @override
  String backupRestoreApkgExportFailed(String path) {
    return 'The Anki deck could not be packaged from this database: $path';
  }

  @override
  String get ankiSyncStatusProtocolFailed =>
      'The sync server response is invalid or incomplete. Check that the server supports Anki sync v10.';

  @override
  String get ankiSyncStatusLoginRequired =>
      'Log in to Anki sync before continuing.';

  @override
  String get ankiSyncStatusInvalidServerUrl =>
      'Enter a valid HTTP or HTTPS sync server address.';

  @override
  String get ankiSyncStatusHttpsRequired =>
      'Remote self-hosted sync servers must use HTTPS.';

  @override
  String get ankiSyncStatusConnectionTimeout =>
      'The sync request timed out. Check the server address and network, then retry.';

  @override
  String get ankiSyncStatusTlsFailure =>
      'The server certificate could not be verified. Check the certificate or configure a custom CA.';

  @override
  String get ankiSyncStatusConnectionFailure =>
      'Could not connect to the sync server. Check the address and network.';

  @override
  String get ankiSyncStatusRequestFailure =>
      'The sync request failed. Check the server and network, then retry.';

  @override
  String ankiSyncStatusServerHttpError(int statusCode) {
    return 'The sync server returned HTTP $statusCode.';
  }

  @override
  String ankiSyncStatusResponseTooLarge(int limitMb) {
    return 'The sync response exceeded the $limitMb MB limit.';
  }

  @override
  String get ankiSyncStatusLocalFileFailure =>
      'A local sync file could not be read or cleaned up. Check disk access and retry.';

  @override
  String get ankiSyncStatusCollectionInvalid =>
      'The collection could not be opened, updated, or passed SQLite/schema validation. Restore a valid collection or download it again.';

  @override
  String ankiSyncStatusServerAuthRejected(int statusCode) {
    return 'The sync server rejected the request (HTTP $statusCode). Check the login credentials and server permissions.';
  }

  @override
  String ankiSyncStatusServerEndpointNotFound(int statusCode) {
    return 'The sync endpoint could not be found (HTTP $statusCode). Check the server address.';
  }

  @override
  String get ankiSyncStatusMediaProtocolFailed =>
      'The media sync server returned an invalid response. Check that it supports Anki media sync and try again.';

  @override
  String get ankiSyncStatusMediaIndexCorrupt =>
      'The local media sync index is corrupted. Reset media sync data and try again.';

  @override
  String get ankiSyncStatusMediaIndexFailure =>
      'The local media sync index could not be read or updated.';

  @override
  String get ankiSyncStatusMediaChecksumMismatch =>
      'A downloaded media file failed checksum validation. Retry media sync.';

  @override
  String ankiSyncStatusMediaFilenameConflict(String filename) {
    return 'The media file “$filename” has conflicting local and server changes. Back it up and resolve the name conflict before retrying.';
  }

  @override
  String ankiSyncStatusMediaInvalidFilename(String filename) {
    return 'The media filename “$filename” cannot be synchronized. Rename it to a valid Anki filename and retry.';
  }

  @override
  String ankiSyncStatusMediaFileSizeLimit(int limitMb) {
    return 'A media file is empty or exceeds the $limitMb MB limit.';
  }

  @override
  String ankiSyncStatusMediaBatchLimitExceeded(int count, int limit) {
    return 'The media archive contains $count entries; the maximum is $limit including its manifest.';
  }

  @override
  String get ankiSyncStatusMediaSanityCheckFailed =>
      'Media sync verification failed. Retry the sync.';

  @override
  String get ankiWebSyncUnsupportedPlatform =>
      'Sign in to AnkiWeb to sync on web. Open Anki settings with the cloud icon to log in.';

  @override
  String get ankiWebDecksUnsupportedPlatform =>
      'To browse or manage decks on web, sign in to AnkiWeb using the cloud icon.';

  @override
  String get ankiStatsUnsupportedPlatform =>
      'Anki statistics are unavailable on this platform.';

  @override
  String get ankiSyncStatusDeviceClockMismatch =>
      'The device clock differs from the sync server by more than 5 minutes. Correct the clock and try again.';

  @override
  String get ankiSyncStatusFullDownloadRequired =>
      'The sync sanity check failed and local changes were rolled back. Download the server collection in full, then try again.';

  @override
  String get ankiSyncStatusFullTransferRequired =>
      'This collection cannot be synchronized incrementally. Choose a full upload or download to continue.';

  @override
  String get ankiSyncStatusIncrementalSyncFailed =>
      'Incremental sync could not complete. Check the server and connection, then try again.';

  @override
  String get emojiCategorySmileys => 'Smileys';

  @override
  String get emojiCategoryPeople => 'People';

  @override
  String get emojiCategoryAnimals => 'Animals';

  @override
  String get emojiCategoryFood => 'Food';

  @override
  String get emojiCategoryActivities => 'Activities';

  @override
  String get emojiCategoryTravel => 'Travel';

  @override
  String get emojiCategoryObjects => 'Objects';

  @override
  String get emojiCategorySymbols => 'Symbols';

  @override
  String get emojiCategoryFlags => 'Flags';

  @override
  String get languageNameSpanish => 'Spanish';

  @override
  String get languageNameJapanese => 'Japanese';

  @override
  String get languageNameFrench => 'French';

  @override
  String get languageNameGerman => 'German';

  @override
  String get languageNameArabic => 'Arabic';

  @override
  String fileManagerDeleteEmptyFolderWithSubfoldersConfirm(
    num count,
    Object name,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Its $count nested folders will also be deleted.',
      one: 'Its 1 nested folder will also be deleted.',
    );
    return 'Delete empty folder “$name”? $_temp0';
  }

  @override
  String get providerMaxUploadSizePositive =>
      'Maximum upload size must be a positive number.';

  @override
  String get ocrSamplingTemperatureOutOfRange =>
      'Stored temperature is outside 0–2. Adjust the slider or turn it off before saving.';

  @override
  String get ocrSamplingTopPOutOfRange =>
      'Stored top-P is outside 0–1. Adjust the slider or turn it off before saving.';

  @override
  String get ocrSamplingSliderRepairRequired =>
      'Adjust each out-of-range sampling slider or turn it off before saving.';

  @override
  String get endpointResponsesApi => 'OpenAI Responses API';

  @override
  String get providerResponsesEndpointHelp =>
      'Use the Responses URL configured for this provider, such as /v1/responses. Stroom sends it as configured.';

  @override
  String get assistantSchemaNonEmptyString => 'Non-empty string';

  @override
  String get assistantSchemaIso8601OptionalString =>
      'ISO 8601 string, optional';

  @override
  String get assistantSchemaOptionalObject => 'Optional object';

  @override
  String get assistantSchemaObjectList => 'Object list';

  @override
  String get assistantSchemaSameOriginRelativePath =>
      'Same-origin relative path';

  @override
  String get assistantSchemaSha256HexString =>
      '64-character hexadecimal string';

  @override
  String get assistantSchemaOptionalStringList => 'Optional string list';

  @override
  String get assistantSchemaPositiveInteger => 'Positive integer';

  @override
  String get assistantSchemaInteger => 'Integer';

  @override
  String get assistantSchemaModelConfiguredOnDevice =>
      'Model configured on this device';

  @override
  String get assistantSchemaOptionalStringListNoTools =>
      'Optional string list (no tools currently available)';

  @override
  String get assistantSchemaOptionalString => 'Optional string';

  @override
  String get assistantSchemaString => 'String';

  @override
  String get assistantSchemaCharacterRangeBool =>
      '100–100000 characters / bool';

  @override
  String get attachmentHealth => 'Attachment health';

  @override
  String get attachmentMissing => 'Original missing';

  @override
  String get attachmentPreviewOnly => 'Preview only';

  @override
  String get attachmentRelink => 'Relink file';

  @override
  String get attachmentCheckFailed =>
      'Could not check or save attachments. Please retry.';

  @override
  String get attachmentMismatch =>
      'The file size or content does not match the original.';

  @override
  String get attachmentFixed => 'Attachment restored';

  @override
  String get attachmentScan => 'Check files';

  @override
  String get attachmentDraft => 'Draft';

  @override
  String get attachmentTotal => 'Attachments';

  @override
  String get attachmentRepair => 'Find local copy';

  @override
  String attachmentExportIssues(int count) {
    return 'Attachment issues ($count)';
  }

  @override
  String get attachmentExportExplanation =>
      'Some original files are missing or have invalid references. Continuing keeps the messages and attachment details. Stroom will try to repair the affected attachments at the next startup.';

  @override
  String get attachmentExportContinue => 'Continue backup';

  @override
  String get mermaidWorkspaceXychart => 'Bar and line chart';

  @override
  String get mermaidWorkspaceArchitecture => 'Architecture';

  @override
  String get mermaidWorkspaceC4 => 'C4 architecture';

  @override
  String get mermaidWorkspaceKanban => 'Kanban';

  @override
  String get mermaidWorkspaceRadar => 'Radar chart';

  @override
  String get mermaidWorkspaceSankey => 'Sankey diagram';

  @override
  String get mermaidWorkspaceQuadrant => 'Quadrant chart';

  @override
  String get mermaidWorkspaceTreemap => 'Treemap';

  @override
  String get mermaidWorkspaceVenn => 'Venn diagram';

  @override
  String get mermaidWorkspacePacket => 'Packet diagram';

  @override
  String get mermaidWorkspaceIshikawa => 'Fishbone diagram';

  @override
  String get mermaidWorkspaceCynefin => 'Cynefin framework';

  @override
  String get mermaidWorkspaceEventModeling => 'Event modeling';

  @override
  String get mermaidWorkspaceRailroad => 'Railroad diagram';

  @override
  String get mermaidWorkspaceWardley => 'Wardley map';

  @override
  String get mermaidWorkspaceNewchart => 'New chart';

  @override
  String get mermaidWorkspacePastecode => 'Paste code';

  @override
  String get mermaidWorkspaceSearchcharts => 'Search charts';

  @override
  String get mermaidWorkspaceAll => 'All';

  @override
  String get mermaidWorkspaceLogic => 'Logic';

  @override
  String get mermaidWorkspaceData => 'Data';

  @override
  String get mermaidWorkspaceSoftware => 'Software';

  @override
  String get mermaidWorkspacePlanning => 'Planning';

  @override
  String get mermaidWorkspaceAnalysis => 'Analysis';

  @override
  String get mermaidWorkspaceRecent => 'Recent';

  @override
  String get mermaidWorkspaceAllcharts => 'All charts';

  @override
  String get mermaidWorkspaceNomatches => 'No matches';

  @override
  String get mermaidWorkspaceView => 'View';

  @override
  String get mermaidWorkspaceVisualeditor => 'Visual editor';

  @override
  String get mermaidWorkspaceAutomatic => 'Automatic';

  @override
  String get mermaidWorkspaceStacked => 'Stacked';

  @override
  String get mermaidWorkspaceSidebyside => 'Side by side';

  @override
  String get mermaidWorkspaceResizepanels => 'Resize panels';

  @override
  String get mermaidWorkspaceCodeonly => 'Code only';

  @override
  String get mermaidWorkspaceLastvalidpreview => 'Last valid preview';

  @override
  String get mermaidWorkspaceReferencedvalue =>
      'Read only because this value is referenced';

  @override
  String get mermaidWorkspaceRenametaskID =>
      'Rename this task ID in code first';

  @override
  String get mermaidWorkspaceProtecteditem =>
      'Deletion is unavailable to preserve the diagram structure';

  @override
  String get mermaidWorkspaceChecksource => 'Check source';

  @override
  String get mermaidWorkspaceCheckfields => 'Check fields';

  @override
  String get mermaidWorkspaceAddstep => 'Add step';

  @override
  String get mermaidWorkspaceAdddecision => 'Add decision';

  @override
  String get mermaidWorkspaceConnect => 'Connect';

  @override
  String get mermaidWorkspaceStyle => 'Style';

  @override
  String get mermaidWorkspaceNode => 'Node';

  @override
  String get mermaidWorkspaceEditnode => 'Edit node';

  @override
  String get mermaidWorkspaceNodename => 'Node name';

  @override
  String get mermaidWorkspaceNodetype => 'Node type';

  @override
  String get mermaidWorkspaceStep => 'Step';

  @override
  String get mermaidWorkspaceDecision => 'Decision';

  @override
  String get mermaidWorkspaceStart => 'Start';

  @override
  String get mermaidWorkspaceEnd => 'End';

  @override
  String get mermaidWorkspaceFrom => 'From';

  @override
  String get mermaidWorkspaceTo => 'To';

  @override
  String get mermaidWorkspaceEdge => 'Edge';

  @override
  String get mermaidWorkspaceLabel => 'Label';

  @override
  String get mermaidWorkspaceDirection => 'Direction';

  @override
  String get mermaidWorkspaceToptobottom => 'Top to bottom';

  @override
  String get mermaidWorkspaceBottomtotop => 'Bottom to top';

  @override
  String get mermaidWorkspaceLefttoright => 'Left to right';

  @override
  String get mermaidWorkspaceRighttoleft => 'Right to left';

  @override
  String get mermaidWorkspaceUndo => 'Undo';

  @override
  String get mermaidWorkspaceRedo => 'Redo';

  @override
  String get mermaidWorkspaceEdititems => 'Edit items';

  @override
  String get mermaidWorkspaceSort => 'Sort';

  @override
  String get mermaidWorkspaceHidevalues => 'Hide values';

  @override
  String get mermaidWorkspaceShowvalues => 'Show values';

  @override
  String get mermaidWorkspaceAdddata => 'Add data';

  @override
  String get mermaidWorkspaceTitle => 'Title';

  @override
  String get mermaidWorkspaceName => 'Name';

  @override
  String get mermaidWorkspaceSection => 'Section';

  @override
  String get mermaidWorkspaceMessage => 'Message';

  @override
  String get mermaidWorkspaceReply => 'Reply';

  @override
  String get mermaidWorkspaceParticipant => 'Participant';

  @override
  String get mermaidWorkspaceClass => 'Class';

  @override
  String get mermaidWorkspaceInheritance => 'Inheritance';

  @override
  String get mermaidWorkspaceChild => 'Child';

  @override
  String get mermaidWorkspaceParent => 'Parent';

  @override
  String get mermaidWorkspaceState => 'State';

  @override
  String get mermaidWorkspaceOnetomany => 'One to many';

  @override
  String get mermaidWorkspaceRelation => 'Relation';

  @override
  String get mermaidWorkspaceEntity => 'Entity';

  @override
  String get mermaidWorkspaceTask => 'Task';

  @override
  String get mermaidWorkspaceID => 'ID';

  @override
  String get mermaidWorkspaceDays => 'Days';

  @override
  String get mermaidWorkspaceMilestone => 'Milestone';

  @override
  String get mermaidWorkspaceDate => 'Date';

  @override
  String get mermaidWorkspaceValue => 'Value';

  @override
  String get mermaidWorkspaceScore => 'Score';

  @override
  String get mermaidWorkspaceActor => 'Actor';

  @override
  String get mermaidWorkspaceCommit => 'Commit';

  @override
  String get mermaidWorkspaceBranch => 'Branch';

  @override
  String get mermaidWorkspacePeriod => 'Period';

  @override
  String get mermaidWorkspaceEvent => 'Event';

  @override
  String get mermaidWorkspaceBlock => 'Block';

  @override
  String get mermaidWorkspaceRequirement => 'Requirement';

  @override
  String get mermaidWorkspaceDescription => 'Description';

  @override
  String get mermaidWorkspaceDataseries => 'Data series';

  @override
  String get mermaidWorkspaceKind => 'Kind';

  @override
  String get mermaidWorkspaceSeriesname => 'Series name';

  @override
  String get mermaidWorkspaceValues => 'Values';

  @override
  String get mermaidWorkspaceService => 'Service';

  @override
  String get mermaidWorkspaceServiceID => 'Service ID';

  @override
  String get mermaidWorkspaceIcon => 'Icon';

  @override
  String get mermaidWorkspaceGroup => 'Group';

  @override
  String get mermaidWorkspaceConnection => 'Connection';

  @override
  String get mermaidWorkspaceFromservice => 'From service';

  @override
  String get mermaidWorkspaceFromside => 'From side';

  @override
  String get mermaidWorkspaceToside => 'To side';

  @override
  String get mermaidWorkspaceToservice => 'To service';

  @override
  String get mermaidWorkspacePerson => 'Person';

  @override
  String get mermaidWorkspaceRelationship => 'Relationship';

  @override
  String get mermaidWorkspaceFromID => 'From ID';

  @override
  String get mermaidWorkspaceToID => 'To ID';

  @override
  String get mermaidWorkspaceTaskcard => 'Task card';

  @override
  String get mermaidWorkspaceTaskID => 'Task ID';

  @override
  String get mermaidWorkspaceCapabilitycurve => 'Capability curve';

  @override
  String get mermaidWorkspaceCurvename => 'Curve name';

  @override
  String get mermaidWorkspaceAxis => 'Axis';

  @override
  String get mermaidWorkspaceFlow => 'Flow';

  @override
  String get mermaidWorkspaceSource => 'Source';

  @override
  String get mermaidWorkspaceTarget => 'Target';

  @override
  String get mermaidWorkspaceAmount => 'Amount';

  @override
  String get mermaidWorkspacePoint => 'Point';

  @override
  String get mermaidWorkspaceXposition => 'X position';

  @override
  String get mermaidWorkspaceYposition => 'Y position';

  @override
  String get mermaidWorkspaceTreemapitem => 'Treemap item';

  @override
  String get mermaidWorkspaceItem => 'Item';

  @override
  String get mermaidWorkspaceSet => 'Set';

  @override
  String get mermaidWorkspaceSetID => 'Set ID';

  @override
  String get mermaidWorkspaceSize => 'Size';

  @override
  String get mermaidWorkspacePacketfield => 'Packet field';

  @override
  String get mermaidWorkspaceStartbit => 'Start bit';

  @override
  String get mermaidWorkspaceEndbit => 'End bit';

  @override
  String get mermaidWorkspaceCause => 'Cause';

  @override
  String get mermaidWorkspaceDomainitem => 'Domain item';

  @override
  String get mermaidWorkspaceEventframe => 'Event frame';

  @override
  String get mermaidWorkspaceFrame => 'Frame';

  @override
  String get mermaidWorkspaceType => 'Type';

  @override
  String get mermaidWorkspaceGrammarrule => 'Grammar rule';

  @override
  String get mermaidWorkspaceRulename => 'Rule name';

  @override
  String get mermaidWorkspaceExpression => 'Expression';

  @override
  String get mermaidWorkspaceComponent => 'Component';

  @override
  String get mermaidWorkspaceEvolution => 'Evolution';

  @override
  String get mermaidWorkspaceVisibility => 'Visibility';

  @override
  String get mermaidWorkspaceEdit => 'Edit';

  @override
  String get mermaidWorkspaceLegend => 'Legend';

  @override
  String get mermaidWorkspaceColor => 'Color';

  @override
  String get mermaidWorkspaceBlue => 'Blue';

  @override
  String get mermaidWorkspaceGreen => 'Green';

  @override
  String get mermaidWorkspaceOrange => 'Orange';

  @override
  String get mermaidWorkspacePurple => 'Purple';

  @override
  String get mermaidWorkspaceFit => 'Fit';

  @override
  String get mermaidWorkspaceAddbranch => 'Add branch';

  @override
  String get mermaidWorkspaceOptional => 'Optional';

  @override
  String get mermaidWorkspaceOwner => 'Owner';

  @override
  String get mermaidWorkspaceAttribute => 'Attribute';

  @override
  String get mermaidWorkspaceMethod => 'Method';

  @override
  String get mermaidWorkspaceSibling => 'Sibling';

  @override
  String get mermaidWorkspaceLeft => 'Left';

  @override
  String get mermaidWorkspaceRight => 'Right';

  @override
  String get mermaidWorkspaceTop => 'Top';

  @override
  String get mermaidWorkspaceBottom => 'Bottom';

  @override
  String get mermaidWorkspaceDefault => 'Default';

  @override
  String get mermaidWorkspaceForest => 'Forest';

  @override
  String get mermaidWorkspaceNeutral => 'Neutral';

  @override
  String get mermaidWorkspaceDark => 'Dark';

  @override
  String get mermaidWorkspaceLine => 'Line';

  @override
  String get mermaidWorkspaceBar => 'Bar';

  @override
  String get mermaidWorkspaceCommand => 'Command';

  @override
  String get mermaidWorkspaceProcessor => 'Processor';

  @override
  String get mermaidWorkspaceReadmodel => 'Readmodel';

  @override
  String get systemNotificationsTitle => 'System notifications';

  @override
  String get systemNotificationsDescription =>
      'Use system alerts when Stroom is in the background or in-app notifications are off.';

  @override
  String get notificationInboxHeading => 'Unread notifications';

  @override
  String get notificationInboxRead => 'Read';

  @override
  String get notificationInboxReadAll => 'Mark all read';

  @override
  String get notificationInboxOpenTask => 'Open task';

  @override
  String get notificationConversationReplySuccess => 'Assistant replied';

  @override
  String get notificationConversationReplyFailed => 'Reply failed';

  @override
  String get notificationInboxOpenConversation => 'Open conversation';

  @override
  String get notificationInboxOpenResult => 'Open result';

  @override
  String get notificationInboxPreview => 'Preview flow';

  @override
  String get notificationInboxNewItems => 'New notifications';

  @override
  String get notificationSettingsInAppSection => 'In-app notifications';

  @override
  String get notificationSettingsInAppTitle => 'Show task updates in Stroom';

  @override
  String get notificationSettingsInAppDescription =>
      'Keep task updates in the app as an island, floating ball, and unread list.';

  @override
  String get notificationReadArchiveTitle => 'Read archive';

  @override
  String get notificationReadArchiveEmpty => 'No read notifications yet.';

  @override
  String get notificationReadArchiveClear => 'Clear archive';

  @override
  String get notificationReadArchiveClearTitle => 'Clear read archive?';

  @override
  String get notificationReadArchiveClearMessage =>
      'This removes all saved read notification records.';

  @override
  String get notificationReadArchiveCancel => 'Cancel';

  @override
  String get notificationReadArchiveTask => 'Task';

  @override
  String get notificationReadArchiveSynthesis => 'Synthesis';

  @override
  String get notificationReadArchiveCatCatch => 'CatCatch';

  @override
  String get notificationReadArchiveTaskFlow => 'Task flow';

  @override
  String get notificationReadArchiveConversation => 'Conversation';

  @override
  String get notificationReadArchiveUnknown => 'Notification';

  @override
  String get notificationReadArchiveSucceeded => 'Succeeded';

  @override
  String get notificationReadArchiveFailed => 'Failed';

  @override
  String get notificationReadArchiveOpen => 'Open';

  @override
  String get notificationReadArchiveOpenUnavailable =>
      'This notification is no longer available.';

  @override
  String notificationReadArchiveSavedCount(int count) {
    return '$count saved notifications';
  }

  @override
  String get notificationReadArchiveClearFailed =>
      'Could not clear the read archive. Please try again.';

  @override
  String notificationActiveTaskCount(int count) {
    return '$count active tasks';
  }

  @override
  String get assistantMarketLocalTemplates => 'Local templates';

  @override
  String get assistantImportCurrentSkills => 'Current skills';

  @override
  String get assistantImportNewSkills => 'New skills';

  @override
  String get assistantImportNoSkills => 'No skills';

  @override
  String get builtInPromptSearch => 'Search built-in assistants';

  @override
  String get builtInPromptCategoryAll => 'All';

  @override
  String get builtInPromptCategoryProgramming => 'Programming';

  @override
  String get builtInPromptCategoryLanguages => 'Languages';

  @override
  String get builtInPromptCategoryWriting => 'Writing';

  @override
  String get builtInPromptCategoryLearning => 'Learning';

  @override
  String get builtInPromptAlreadyAdded => 'Added';

  @override
  String get builtInPromptCreateCopy => 'Create a copy';

  @override
  String builtInPromptAddedSnackbar(Object name) {
    return 'Added $name';
  }

  @override
  String get builtInPromptAddFailed => 'Could not add assistant. Try again.';

  @override
  String get chatAttachmentTrayExpand => 'Expand attachments';

  @override
  String get chatAttachmentTrayCollapse => 'Collapse attachments';

  @override
  String chatAttachmentTrayImageCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count images',
      one: '$count image',
    );
    return '$_temp0';
  }

  @override
  String chatAttachmentTrayVideoCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count videos',
      one: '$count video',
    );
    return '$_temp0';
  }

  @override
  String chatAttachmentTrayAudioCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count audio files',
      one: '$count audio file',
    );
    return '$_temp0';
  }

  @override
  String chatAttachmentTrayFileCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '$count file',
    );
    return '$_temp0';
  }

  @override
  String chatAttachmentTraySelected(Object count) {
    return 'Selected attachments · $count';
  }

  @override
  String get chatAttachmentDetails => 'Attachment details';

  @override
  String get chatSelectText => 'Select text';

  @override
  String get chatToolRead => 'Read';

  @override
  String get chatToolWrite => 'Write';

  @override
  String get chatToolRun => 'Run';

  @override
  String get chatToolFetch => 'Fetch';

  @override
  String get chatToolUpdateTasks => 'Update tasks';

  @override
  String get chatToolViewTasks => 'View tasks';

  @override
  String chatTurnSteps(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count steps',
      one: '1 step',
    );
    return '$_temp0';
  }

  @override
  String chatTurnTokens(int count, String value) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$value tokens',
      one: '$value token',
    );
    return '$_temp0';
  }

  @override
  String chatTurnToolCalls(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tool calls',
      one: '1 tool call',
    );
    return '$_temp0';
  }

  @override
  String chatTurnMessages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count messages',
      one: '1 message',
    );
    return '$_temp0';
  }

  @override
  String chatTurnThoughts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count thoughts',
      one: '1 thought',
    );
    return '$_temp0';
  }

  @override
  String get chatFavorites => 'Favorites';

  @override
  String get chatNoFavorites =>
      'No favorites yet. Star a model to add it here.';

  @override
  String get chatAllProviders => 'All providers';

  @override
  String get chatAssistants => 'Assistants';

  @override
  String get chatTopics => 'Topics';

  @override
  String get chatManageTopics => 'Manage topics';

  @override
  String get chatAddMenu => 'Attachments and settings';

  @override
  String get chatTopicsPinned => 'Pinned';

  @override
  String get chatTopicsToday => 'Today';

  @override
  String get chatTopicsYesterday => 'Yesterday';

  @override
  String get chatAssistantRail => 'Assistant sidebar';

  @override
  String get chatAssistantNames => 'Assistant names';

  @override
  String get chatDraftUnavailable =>
      'Conversation unavailable. Copy your text before closing.';

  @override
  String get chatSkills => 'Skills';

  @override
  String get chatSkillsClear => 'Clear selected skills';

  @override
  String get skillPickerTitle => 'Choose skills';

  @override
  String get skillPickerSearch => 'Search skills';

  @override
  String get chatReferenceSearch => 'Search skills or tools';

  @override
  String get chatReferenceNoMatches => 'No matching skills or tools.';

  @override
  String skillPickerSelected(int count) {
    return '$count selected';
  }

  @override
  String get skillPickerNew => 'New skill';

  @override
  String get skillPickerManage => 'Manage skills';

  @override
  String get skillPickerEmpty => 'No skills yet. Create one to get started.';

  @override
  String get skillPickerNoMatches => 'No matching skills.';

  @override
  String get skillNameLabel => 'Name';

  @override
  String get skillDescriptionLabel => 'Description';

  @override
  String get skillDescriptionRequired => 'A description is required.';

  @override
  String get skillInstructionsLabel => 'Instructions';

  @override
  String get skillCreateAction => 'Create';

  @override
  String get skillPickerOptions => 'Skill options';

  @override
  String get skillPickerCancel => 'Cancel';

  @override
  String get skillPickerDone => 'Done';

  @override
  String get skillEditTitle => 'Edit skill';

  @override
  String get skillSaveAction => 'Save changes';

  @override
  String skillRevision(int revision) {
    return 'Revision $revision';
  }

  @override
  String get skillDuplicateAction => 'Duplicate';

  @override
  String get skillPickerMissingHelp =>
      'This skill is unavailable in the local library.';

  @override
  String skillUnavailable(String id) {
    return 'Unavailable skill: $id';
  }

  @override
  String get skillImportAction => 'Import skill';

  @override
  String get skillImportPreviewTitle => 'Review skill import';

  @override
  String skillImportConflict(String name) {
    return 'A skill named \"$name\" already exists.';
  }

  @override
  String get skillImportCopyAction => 'Import as a copy';

  @override
  String get skillImportReplaceAction => 'Replace existing skill';

  @override
  String get skillExportAction => 'Export SKILL.md';

  @override
  String get skillDeleteTitle => 'Delete skill';

  @override
  String skillDeleteConfirm(String name) {
    return 'Delete \"$name\"?';
  }

  @override
  String skillDeleteReferenced(String name) {
    return '\"$name\" is used by these assistants:';
  }

  @override
  String get skillDeleteUnlinkNotice =>
      'Deleting leaves an unavailable skill reference in each listed assistant.';

  @override
  String get skillDeleteAction => 'Delete';

  @override
  String get skillBackupSafetyNotice => 'A backup is saved before this change.';

  @override
  String get skillRestoreTitle => 'Restore skill library';

  @override
  String get skillRestoreConfirmTitle => 'Confirm restore';

  @override
  String skillRestoreConfirm(int count) {
    return 'Replace the current library with $count skills from this backup?';
  }

  @override
  String get skillNoBackup => 'No skill library backups are available.';

  @override
  String skillBackupEntry(int index) {
    return 'Backup $index';
  }

  @override
  String get skillOperationFailed => 'Skill operation failed';

  @override
  String get assistantSkillsTitle => 'Skills';

  @override
  String get assistantCapabilitiesTitle => 'Capabilities';

  @override
  String assistantSelectedSkillCount(String count) {
    return '$count selected';
  }

  @override
  String get chatSkillsUnavailable =>
      'Selected skills are no longer available to this assistant.';

  @override
  String get chatSkillsFailed =>
      'Could not load the selected skills. Your draft is still here.';

  @override
  String get chatSkillsTooLong =>
      'Selected skills exceed the request size limit.';

  @override
  String chatSkillsSizeEstimate(int count) {
    return '~$count characters';
  }

  @override
  String get temporaryConversationRetention => 'Temporary chat retention';

  @override
  String get temporaryConversationRetentionDescription =>
      'Temporary chats show a timer capsule as soon as they are enabled. The countdown starts only after you leave the conversation; it is deleted when time runs out.';

  @override
  String get temporaryConversationRetentionPickerTitle =>
      'Temporary chat retention';

  @override
  String get temporaryConversationRetentionResumeDescription =>
      'Returning to a temporary chat pauses the countdown. It resumes with this duration the next time you leave.';

  @override
  String get temporaryConversationDuration5Minutes => '5 minutes';

  @override
  String get temporaryConversationDuration15Minutes => '15 minutes';

  @override
  String get temporaryConversationDuration30Minutes => '30 minutes';

  @override
  String get temporaryConversationDuration1Hour => '1 hour';

  @override
  String get temporaryConversationDuration24Hours => '24 hours';

  @override
  String get settingsSearchHint => 'Search settings';

  @override
  String get capabilitiesSettingsTitle => 'Capabilities';

  @override
  String get settingsGroupGeneral => 'General';

  @override
  String get settingsGroupModelConversation => 'Models & Conversation';

  @override
  String get settingsGroupDataApp => 'Data & App';

  @override
  String get settingsDestinationNotificationsBackground =>
      'Notifications & Background';

  @override
  String get settingsDestinationProviderSettings => 'Provider Settings';

  @override
  String get settingsDestinationSystemAssistantContext =>
      'System Assistant & Context';

  @override
  String get settingsDestinationDataPrivacy => 'Data & Privacy';

  @override
  String get settingsDestinationAbout => 'About Stroom';

  @override
  String get providerSearchServicesAndTools => 'Search services and tools';

  @override
  String get providerClearSearch => 'Clear search';

  @override
  String get providerManageGroups => 'Manage groups';

  @override
  String providerSearchGroupSummary(int count) {
    return '$count tools · web search and search services';
  }

  @override
  String providerMcpGroupSummary(int count) {
    return '$count services';
  }

  @override
  String get providerTodoToolTitle => 'To-do';

  @override
  String get capabilitiesPageTitle => 'Capabilities';

  @override
  String get capabilitiesSkillsTab => 'Skills';

  @override
  String get capabilitiesToolsTab => 'Tools';

  @override
  String get capabilitiesBuiltInSection => 'Built-in skills';

  @override
  String get capabilitiesMySkillsSection => 'My skills';

  @override
  String get capabilitiesGlobalSkills => 'Skills enabled globally';

  @override
  String get capabilitiesNewSkillsDefaultAll =>
      'New skills are enabled for all assistants by default.';

  @override
  String get capabilitiesIntelligentUiDescription =>
      'Create interactive charts, forms and demos on demand.';

  @override
  String get capabilitiesAllAssistants => 'Available to all assistants';

  @override
  String get capabilitiesManageAssistants => 'Manage assistant permissions';

  @override
  String get capabilitiesAssistantAccessSubtitle =>
      'Follow global permissions unless disabled here.';

  @override
  String get capabilitiesMcpServices => 'Services';

  @override
  String get capabilitiesRestoreGlobal => 'Restore global settings';

  @override
  String get capabilitiesResetAssistant => 'Restore assistant defaults';

  @override
  String capabilitiesAssistantUsage(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count assistants',
      one: '1 assistant',
      zero: 'no assistants',
    );
    return '$_temp0';
  }

  @override
  String get capabilitiesAssistantScope => 'Assistant scope';

  @override
  String get capabilitiesAssistantFollowGlobal => 'Follows global settings';

  @override
  String get capabilitiesAssistantEnabled => 'Enabled for this assistant';

  @override
  String get capabilitiesAssistantDisabled => 'Disabled for this assistant';

  @override
  String get capabilitiesDisabledGlobally => 'Disabled globally';

  @override
  String skillLoadedLabel(String name) {
    return 'Loaded skill · $name';
  }

  @override
  String skillFailedLabel(String name) {
    return 'Skill loading failed · $name';
  }

  @override
  String get chatJumpTitle => 'Jump';

  @override
  String get chatJumpMessages => 'Messages';

  @override
  String get chatJumpParagraphs => 'Headings';

  @override
  String get chatJumpNoHeadings => 'This message has no headings';

  @override
  String get chatJumpAll => 'All';

  @override
  String get chatJumpUser => 'User';

  @override
  String get chatJumpAssistant => 'Assistant';

  @override
  String get chatJumpFirst => 'First message';

  @override
  String get chatJumpMessageStart => 'Message start';

  @override
  String get chatJumpPrevious => 'Previous message';

  @override
  String get chatJumpNext => 'Next message';

  @override
  String get chatJumpLast => 'Last message';

  @override
  String get chatJumpLoadFailed => 'Could not load message history. Try again.';

  @override
  String get chatNoTextMessage => 'No text';

  @override
  String get homeToolsGridView => 'Grid view';

  @override
  String get homeToolsListView => 'List view';

  @override
  String get homeOcrDescription => 'Read text from photos and scans';

  @override
  String get homeAsrDescription => 'Transcribe audio recordings';

  @override
  String get homeWebDownloadDescription =>
      'Download video or audio from a web page';

  @override
  String get homeAudioSeparationDescription =>
      'Extract the soundtrack from a video';

  @override
  String get homeTtsDescription => 'Read written text aloud';

  @override
  String get homeChartsDescription => 'Build diagrams with Mermaid';

  @override
  String get homeMathDescription => 'Plot functions on a graph';

  @override
  String get homeAnkiDescription => 'Review cards with spaced repetition';

  @override
  String get cameraCaptureSettings => 'Photo capture';

  @override
  String get cameraCaptureStroom => 'Stroom camera';

  @override
  String get cameraCaptureStroomDescription =>
      'Capture inside the current screen';

  @override
  String get cameraCaptureSystem => 'System camera';

  @override
  String get cameraCaptureSystemDescription =>
      'Open the camera app on your device';

  @override
  String get cameraCaptureAppliesTo =>
      'This choice applies to chat, Gallery, and text recognition.';

  @override
  String get inlineCameraUnavailable => 'Camera unavailable';

  @override
  String get inlineCameraOpenSystem => 'Open system camera';

  @override
  String get inlineCameraFlash => 'Flash';

  @override
  String get inlineCameraSwitch => 'Switch camera';

  @override
  String get inlineCameraCloseOptions => 'Close camera options';

  @override
  String get inlineCameraBack => 'Back';

  @override
  String get inlineCameraTakePhoto => 'Take photo';

  @override
  String get inlineCameraMoreOptions => 'More camera options';

  @override
  String get cameraCaptureSaveFailed => 'Could not save camera preference.';

  @override
  String get assistantRemoteCatalogTitle => 'Connect remote assistants';

  @override
  String get assistantImportDirectFileTitle => 'Import assistant file';

  @override
  String get assistantImportDirectFileUrlLabel => 'Assistant file URL';

  @override
  String get assistantImportDirectFileAction => 'Import file';

  @override
  String get assistantRemoteCatalogUrlHint => 'https://…/catalog.json';

  @override
  String get assistantImportDirectFileUrlHint => 'https://…/assistant.json';

  @override
  String get assistantImportUrlLabel => 'Catalog or assistant file URL';

  @override
  String get assistantImportAutomaticUpdates => 'Automatic updates';

  @override
  String get assistantImportAutomaticUpdatesHint =>
      'Check for updates to imported assistants.';

  @override
  String get assistantUpdateSubscription => 'Subscribe to assistant updates';

  @override
  String get assistantCheckForUpdates => 'Check for updates';

  @override
  String get assistantRestorePreviousVersion => 'Restore previous version';

  @override
  String get assistantUpdatePreferenceSaveFailed =>
      'Could not save update preference';

  @override
  String get assistantRestoreSaveFailed =>
      'Could not save the restored assistant version';

  @override
  String get assistantPreviousVersionRestored => 'Previous version restored';

  @override
  String get assistantImportSafetyReview => 'Safety review';

  @override
  String get assistantImportSafetyReviewHint =>
      'Review prompts with the configured model; API usage may apply.';

  @override
  String get assistantImportFileSection => 'Direct assistant file URL';

  @override
  String get assistantImportLoadCatalog => 'Read catalog';

  @override
  String get assistantImportFileAction => 'Import assistant file';

  @override
  String get assistantGoToChat => 'Go to chat';

  @override
  String get assistantMarketAdded => 'Assistant added';

  @override
  String get assistantMarketGoToChat => 'Go to chat';

  @override
  String get assistantMarketRetry => 'Retry';

  @override
  String get assistantMarketSearchOfficial => 'Search official assistants';

  @override
  String get assistantMarketRefreshCatalog => 'Refresh catalog';

  @override
  String get assistantMarketUnavailable =>
      'Official assistants are unavailable';

  @override
  String get assistantMarketNoMatches => 'No matching assistants';

  @override
  String get assistantMarketPromptPreview => 'Prompt preview';

  @override
  String get assistantMarketAddAssistant => 'Add assistant';

  @override
  String get assistantImportPasteLink => 'Paste link';

  @override
  String get assistantImportPasteHelp =>
      'Paste one assistant HTTPS link, then preview it before adding.';

  @override
  String get assistantImportWebLimit =>
      'The web app supports the official catalog only. Direct links are available on desktop and mobile.';

  @override
  String get assistantImportPreviewAssistant => 'Preview assistant';

  @override
  String get assistantImportAlreadyCurrent =>
      'This assistant is already at this version or newer.';

  @override
  String get assistantImportReviewUpdate => 'Review assistant update';

  @override
  String get assistantImportCurrentPrompt => 'Current prompt';

  @override
  String get assistantImportNewPrompt => 'New prompt';

  @override
  String get assistantImportUpdateAction => 'Update';

  @override
  String get assistantImportUpdateFailed =>
      'Could not update assistant. Try again.';

  @override
  String get assistantImportAdded => 'Assistant added';

  @override
  String get assistantImportFormatGuide => 'View file format example';

  @override
  String get assistantImportFormatTitle => 'Assistant file format';

  @override
  String get assistantImportStep1Title => 'Create the assistant file';

  @override
  String get assistantImportStep1Description =>
      'Create one Markdown file for each assistant.';

  @override
  String get assistantImportStep2Title => 'Publish the HTTPS link';

  @override
  String get assistantImportStep2Description =>
      'Use a public HTTPS URL that opens directly to the file contents.';

  @override
  String get assistantImportStep3Title => 'Publish an update';

  @override
  String get assistantImportStep3Description =>
      'Keep the URL and id stable. Increase version when you publish a change.';

  @override
  String get assistantImportExampleCopied => 'Example copied';

  @override
  String get assistantImportCopyExample => 'Copy example';

  @override
  String get assistantImportFullPrompt => 'Full prompt';

  @override
  String get assistantImportSeeFullPrompt => 'See full prompt';

  @override
  String get assistantImportSkillsLabel => 'Skills';

  @override
  String get assistantImportSubscribeTitle => 'Subscribe to assistant updates';

  @override
  String get assistantImportSubscribeDescription =>
      'Notify me when a new version is available; I will confirm updates.';

  @override
  String get assistantMarketCachedFailure =>
      'Showing the cached catalog; refresh failed.';

  @override
  String get llmCliLogin => 'Sign in with browser';

  @override
  String get llmWebsiteImportGuide =>
      'Sign in with the built-in browser and check the account. If Import is available, use it and save here. You can also enter credentials manually.';

  @override
  String get llmWebsiteImported =>
      'Sign-in details imported. Check the account and save.';

  @override
  String get llmWebsiteManualReturn =>
      'After signing in, return here to enter your credentials manually and save.';

  @override
  String llmAccountAuthSource(Object source) {
    return 'Authentication source: $source';
  }

  @override
  String get llmAccountUiAWSCredentials => 'AWS Credentials JSON';

  @override
  String get llmAccountUiAuthenticationMethod => 'Authentication method';

  @override
  String get llmAccountUiCheckZed => 'Check Zed Keychain?';

  @override
  String get llmAccountUiCredentialsNot =>
      'Credentials not imported. The keychain item might have been changed, access was denied, or secure storage is unavailable.';

  @override
  String get llmAccountUiCredentialsText => 'Credentials';

  @override
  String get llmChangeProvider => 'Change';

  @override
  String get llmAccountUiLegacyOAuth => 'Legacy OAuth (not supported)';

  @override
  String get llmAccountUiLogIn => 'Log in to Trae SOLO within Stroom';

  @override
  String get llmAccountUiLoginCallbacks =>
      'Login callbacks are only received locally and written to the secure credential store; no callback addresses or browsing history are saved.';

  @override
  String get llmAccountUiLoginMeta => 'Login Meta Muse Code';

  @override
  String get llmAccountUiLoginTo => 'Login to Kimi Code CLI';

  @override
  String get llmAccountUiLoginToKilo => 'Login to Kilo Code';

  @override
  String get llmAccountUiMetaMuseOAuth =>
      'Meta Muse OAuth only opens the model directory obtained by the subscription account from the API.';

  @override
  String get llmAccountUiPleaseEnterYourCredentials =>
      'Please enter your credentials.';

  @override
  String get llmAccountUiProviderText => 'provider';

  @override
  String get llmAccountUiQoderOAuth =>
      'Qoder OAuth requires the service administrator to provide the complete OAuth authorize, token, user-info URL, and client credentials. Only the DashScope API key and sensitive OAuth credentials are saved in platform secure storage after authorization; browser cookies are not used. Refresh grant is not defined upstream; please reauthorize if credentials expire.';

  @override
  String get llmAccountUiReAuthentication => 'Re-authentication required';

  @override
  String get llmAccountUiReauthenticateThe =>
      'Reauthenticate the standalone CLI login configuration for this account.';

  @override
  String get llmAccountUiServiceProvider => 'Service provider default';

  @override
  String get llmAccountUiThisAuthentication =>
      'This authentication method does not require entering credentials';

  @override
  String get llmAccountUiUpstreamAuthentication =>
      'Upstream authentication failed';

  @override
  String get llmAccountUiXAIOAuth =>
      'xAI OAuth only opens the model directory obtained by the account from the API.';

  @override
  String get llmAmazonQOAuthPrerequisites =>
      'Import AWS Builder ID OAuth credential JSON with a refresh_token; access_token, clientId, and clientSecret are optional. If client credentials are missing, Stroom registers a client through AWS OIDC to refresh the token. Tokens go directly to secure storage; browser cookies are not read. Supported regions: us-east-1 and eu-central-1.';

  @override
  String get llmAuthenticationMethodLabel => 'Authentication method';

  @override
  String llmAuthorizationSource(Object source) {
    return 'Authorization source: $source';
  }

  @override
  String get llmCheckZedKeychain => 'Check Zed keychain?';

  @override
  String llmConfirmDeleteAccountWithOAuth(String account) {
    return 'Delete “$account”, revoke its OAuth authorization, and remove the account from model groups?';
  }

  @override
  String get llmDevinReauthSubtitle =>
      'Reauthenticate this account’s separate CLI sign-in.';

  @override
  String get llmDevinReauthTitle => 'Sign in to the official Devin CLI again';

  @override
  String get llmGitlabOAuthPrerequisites =>
      'GitLab Duo OAuth requires a registered GitLab application with callback http://localhost:20128/callback and ai_features read_user permission. Enter its client ID and, when required by the app type, its client secret. Tokens are stored securely and refreshed when supported. A PAT can be selected separately.';

  @override
  String get llmGoogleOAuthPrerequisites =>
      'This uses Google Generative Language API OAuth. It requires a Google Cloud project you manage, the Generative Language API enabled, and a configured Desktop OAuth client. Requests are billed to that project; this does not use Code Assist or AI Studio web sign-in.';

  @override
  String llmImportCredentialsConfirmTitle(Object provider) {
    return 'Import $provider credentials?';
  }

  @override
  String llmImportStoppedAfterCredentialFailure(int count) {
    return 'Imported $count account(s). Remaining credentials were not imported because the keychain item changed, access was denied, or secure storage is unavailable.';
  }

  @override
  String get llmImportZedCredentials => 'Import API credentials from Zed';

  @override
  String get llmKeepOAuthClientSecretHelp =>
      'Stored only in secure platform storage; leave empty to keep the current OAuth client secret.';

  @override
  String get llmOAuthBrowserChoiceTitle => 'Choose sign-in browser';

  @override
  String get llmOAuthBrowserInApp => 'Built-in browser';

  @override
  String get llmOAuthBrowserSystem => 'System browser';

  @override
  String get llmGoogleOAuthBilling =>
      'Requests are billed to your Google Cloud project. Personal subscriptions do not apply.';

  @override
  String get llmGoogleOAuthSetup => 'Google OAuth setup';

  @override
  String llmOAuthGuideTitle(Object provider) {
    return 'Connect $provider';
  }

  @override
  String get llmOAuthGuideStepOne => 'Open the authorization page.';

  @override
  String get llmOAuthGuideStepTwo =>
      'Sign in and approve access on this same device. Keep Stroom open.';

  @override
  String get llmOAuthGuideStepThree =>
      'Stroom waits for and validates the callback, then saves the account automatically.';

  @override
  String get llmOAuthGuideWaiting => 'Waiting for authorization…';

  @override
  String get llmOAuthSystemOnly =>
      'In-app sign-in is unavailable. Use the system browser.';

  @override
  String get llmOAuthCopyLink => 'Copy sign-in link';

  @override
  String get llmOAuthGuideTroubleshootTitle =>
      'If authorization does not return';

  @override
  String get llmOAuthGuideTroubleshoot =>
      'Use the same device and leave Stroom open while you sign in. You can reopen the authorization page. If it fails, cancel and start authorization again from the account editor; the existing account is kept.';

  @override
  String get llmOAuthGuideOpenAction => 'Open authorization';

  @override
  String get llmOAuthGuideOpenAgain => 'Open again';

  @override
  String get llmOAuthGuideOpenFailed =>
      'Could not open the system browser. Try again or cancel.';

  @override
  String get llmOAuthGuideInAppSteps =>
      'Open the authorization page in Stroom.\nSign in and approve access on this device. Keep Stroom open.\nStroom checks the callback and saves the account automatically.';

  @override
  String get llmOAuthGuideOpenInApp => 'Open in Stroom';

  @override
  String get llmOAuthGuideChatGpt =>
      'This connects with your ChatGPT plan. Model access and usage limits follow that plan.';

  @override
  String get llmOAuthGuideGoogle =>
      'Use a Google Cloud project you manage, enable the Generative Language API, and provide a Desktop OAuth client. Requests are billed to that project.';

  @override
  String get llmOAuthGuideGitLab =>
      'Register a GitLab OAuth application with callback http://localhost:20128/callback and scopes ai_features read_user. Enter its client ID and, when required, client secret.';

  @override
  String get llmOAuthGuideQoder =>
      'Ask your Qoder service administrator for the authorization, token, user-info URLs, client ID, and client secret required by setup.';

  @override
  String llmOAuthInstructions(Object provider) {
    return 'Open $provider authorization and enter the code below. Stroom saves the account after authorization.';
  }

  @override
  String llmOAuthLimitationSaveMessage(String limitation) {
    return '$limitation\nSelect a supported authentication method before saving this account.';
  }

  @override
  String llmOpenProviderAuthorization(Object provider) {
    return 'Open $provider';
  }

  @override
  String llmProviderAuthorizationFailed(String provider) {
    return '$provider authorization failed. Please start sign-in again.';
  }

  @override
  String llmProviderCredential(String provider) {
    return 'Credentials provided by $provider';
  }

  @override
  String llmProviderEnterpriseCredentials(String provider) {
    return 'Enterprise credentials provided by $provider';
  }

  @override
  String get llmProviderPresetLabel => 'Provider preset';

  @override
  String llmProviderSessionToken(String provider) {
    return 'Session token provided by $provider';
  }

  @override
  String get llmPublicOauthClientSecretHelp =>
      'Stored only in secure platform storage; public clients may leave this empty.';

  @override
  String get llmReauthorize => 'Reauthorize';

  @override
  String get llmRouteDecisionRequestAuthentication =>
      'Upstream rejected the authentication';

  @override
  String llmSignInProvider(Object provider) {
    return 'Sign in to $provider';
  }

  @override
  String get llmSupportedAuthRequired =>
      'Choose a supported authentication method before saving this account.';

  @override
  String get traeAuthorizationLoadError =>
      'Could not load the sign-in page. Cancel and try again.';

  @override
  String get traeAuthorizationTitle => 'Connect Trae SOLO';

  @override
  String get llmAccountUiEditCredentials => 'Update API credentials';

  @override
  String get providerSetupTitle => 'Add an AI provider';

  @override
  String get providerSetupDescription =>
      'Choose a supported API, then enter its endpoint and, if needed, its API key.';

  @override
  String get providerSetupChooseProvider => 'Choose a provider';

  @override
  String get providerSetupSearchProviders => 'Search providers';

  @override
  String get providerSetupFilterAll => 'All';

  @override
  String get providerSetupCustomEndpoint => 'Custom endpoint';

  @override
  String get providerSetupNoProviders => 'No providers match your search.';

  @override
  String get providerSetupFilterOpenAi => 'OpenAI Chat';

  @override
  String get providerSetupFilterAnthropic => 'Anthropic Messages';

  @override
  String get providerSetupFilterResponses => 'Responses API';

  @override
  String get llmAccountUiAuthUnavailable => 'Unavailable';

  @override
  String get llmSearchProvidersAndPresets =>
      'Search providers or sign-in methods';

  @override
  String llmDeviceAuthorizationTitle(String provider) {
    return 'Connect $provider';
  }

  @override
  String llmDeviceAuthorizationCompleteLink(String provider) {
    return 'Open the $provider link; it may fill in the code automatically.';
  }

  @override
  String llmDeviceAuthorizationPasteCode(String provider) {
    return 'Open $provider verification and enter this code.';
  }

  @override
  String get llmDeviceAuthorizationCopyCode => 'Copy code';

  @override
  String get llmDeviceAuthorizationCodeCopied => 'Verification code copied.';

  @override
  String get llmDeviceAuthorizationCopyFailed =>
      'Could not copy the code. Select it above and copy it manually.';

  @override
  String llmDeviceAuthorizationExpiresIn(String time) {
    return 'Code expires in $time';
  }

  @override
  String get llmDeviceAuthorizationExpiryUnavailable =>
      'The provider does not publish a code expiry. Keep this dialog open; cancel and start again if approval stops responding.';

  @override
  String llmDeviceAuthorizationWaiting(String provider) {
    return 'Waiting for $provider…';
  }

  @override
  String get llmDeviceAuthorizationExpired =>
      'This code has expired. Start a new authorization to get another code.';

  @override
  String get llmDeviceAuthorizationRetry => 'Get a new code';

  @override
  String get llmDeviceAuthorizationOpenFailed =>
      'Could not open the verification page. Try the other browser option or copy the code.';

  @override
  String llmDeviceAuthorizationOpenInApp(String provider) {
    return 'Open $provider in Stroom';
  }

  @override
  String llmDeviceAuthorizationOpenSystem(String provider) {
    return 'Open $provider in system browser';
  }

  @override
  String get llmDeviceAuthorizationInAppShort => 'In Stroom';

  @override
  String get llmDeviceAuthorizationSystemBrowserShort => 'System browser';

  @override
  String llmDeviceAuthorizationApproveStep(String provider) {
    return 'Sign in to $provider and approve access; enter the code if asked.';
  }

  @override
  String get llmDeviceAuthorizationFinishStep =>
      'Stroom checks for approval and saves the account automatically.';

  @override
  String llmDeviceAuthorizationFinishing(String provider) {
    return 'Approval received. Finishing $provider setup…';
  }

  @override
  String llmDeviceAuthorizationLinuxBrowserFailed(String provider) {
    return 'Could not open $provider. Set a default system browser, then retry or copy the code.';
  }

  @override
  String llmAccountGuideGetCredential(String provider, String authentication) {
    return 'Get the required $authentication for $provider from its official account console. Confirm the API is enabled and the credential has model access.';
  }

  @override
  String get llmAccountGuideOAuth =>
      'For a new account, save to start provider authorization and follow the sign-in prompt. Existing authorization is reused; repeat it only if it expires or its configuration changes.';

  @override
  String get llmAccountGuideNoCredential =>
      'This authentication mode needs no credential. Confirm that the provider allows access without one.';

  @override
  String get llmAccountGuideCustomNoAuth =>
      'Enter the service base URL below. Use this option only if the service accepts requests without an API key.';

  @override
  String get llmAccountGuideCustomCredential =>
      'Get the API key from the operator of the service at the configured endpoint.';

  @override
  String get providerSurfacesBack => 'Back';

  @override
  String get providerSurfacesAdd => 'Add';

  @override
  String get providerSurfacesProviders => 'Providers';

  @override
  String get providerSurfacesModels => 'Models';

  @override
  String get providerSurfacesClear => 'Clear search';

  @override
  String get providerSurfacesSearchProviders => 'Search providers';

  @override
  String get providerSurfacesSearchModels => 'Search models';

  @override
  String get providerSurfacesNoResults => 'No results found';

  @override
  String providerSurfacesAccountCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count accounts',
      one: '1 account',
      zero: 'No accounts',
    );
    return '$_temp0';
  }

  @override
  String providerSurfacesModelCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count models',
      one: '1 model',
      zero: 'No models',
    );
    return '$_temp0';
  }

  @override
  String get providerSurfacesAccountActions => 'Account actions';

  @override
  String get providerSurfacesManageGroups => 'Manage model groups';

  @override
  String get providerSurfacesReuseAccount => 'Reuse an existing account';

  @override
  String providerSurfacesAvailableAccounts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count available accounts',
      one: '1 available account',
    );
    return '$_temp0';
  }

  @override
  String get providerSurfacesChooseAccount => 'Choose an account';

  @override
  String get providerSurfacesClose => 'Close';

  @override
  String get providerSurfacesSearchAccounts => 'Search account names';

  @override
  String get providerSurfacesNoAccountsFound => 'No matching accounts found';

  @override
  String get providerSurfacesAccountName => 'Account name';

  @override
  String get providerSurfacesApiKey => 'API key';

  @override
  String get providerSurfacesServiceUrl => 'Service URL';

  @override
  String get providerSurfacesProtocol => 'Protocol';

  @override
  String get providerSurfacesHideKey => 'Hide API key';

  @override
  String get providerSurfacesShowKey => 'Show API key';

  @override
  String get providerSurfacesAccountNameHint => 'e.g. My account';

  @override
  String get providerSurfacesApiKeyHint => 'Paste an API key';

  @override
  String get providerSurfacesServiceUrlHint => 'https://api.example.com/v1';

  @override
  String get providerSurfacesRevealUnavailable => 'API key cannot be revealed';

  @override
  String mediaProviderAddAccount(String brand) {
    return 'Add $brand account';
  }

  @override
  String mediaProviderEditAccount(String brand) {
    return 'Edit $brand account';
  }

  @override
  String mediaProviderAccountService(String service) {
    return 'Account and $service service';
  }

  @override
  String get mediaProviderProtocolOcr => 'OpenAI Chat Completions';

  @override
  String get mediaProviderProtocolAsr => 'OpenAI Audio Transcriptions';

  @override
  String get mediaProviderProtocolTts => 'OpenAI Audio Speech';

  @override
  String get mediaProviderAdvancedSettings => 'Advanced settings';

  @override
  String get mediaProviderReplaceCredential => 'Replace API key';

  @override
  String get mediaProviderRequiredFields =>
      'Enter an account name and a complete API endpoint.';

  @override
  String get mediaProviderSaveFailed =>
      'Could not save the account configuration. Try again.';

  @override
  String get mediaProviderConfirmDestinationTitle =>
      'Confirm service destination';

  @override
  String mediaProviderConfirmDestinationMessage(String origin) {
    return 'Stroom will send requests and, if provided, the API key to this service origin:\n$origin\nContinue only if you trust it.';
  }

  @override
  String get mediaProviderRotateCredentialTitle => 'Replace shared API key';

  @override
  String mediaProviderRotateCredentialMessage(int count, String services) {
    return 'This changes the API key used by $count linked services: $services.';
  }

  @override
  String get mediaProviderConfirmButton => 'Continue';

  @override
  String get mediaProviderTestSucceeded => 'Connection test succeeded';

  @override
  String get mediaProviderTestFailed => 'Connection test failed';

  @override
  String get mediaProviderNoCredential => 'No API key';

  @override
  String get llmRouteSignIn => 'Sign in';

  @override
  String get llmRouteImport => 'Import';

  @override
  String get llmRouteGateway => 'Gateway';

  @override
  String get llmRouteWorkAccount =>
      'Work or school account with a Copilot license. Grants offline access to mail, chats, channels, people, sites, transcripts and external items. Each message creates a retained conversation.';

  @override
  String get llmWebCookieHint =>
      'Browsers prevent web apps from setting the Cookie header. Add this account in the mobile or desktop app.';

  @override
  String get llmNotionRetention =>
      'Each message saves a new conversation in your Notion workspace.';

  @override
  String get llmPersonalSubscription => 'Personal subscription';

  @override
  String get llmPersonalUnavailable =>
      'Personal sign-in is unavailable in this version. An API key cannot renew this account.';

  @override
  String get llmApiKeyBillingNotice =>
      'This key uses API quota and may incur charges. It does not sign you in to your personal chat account.';

  @override
  String get llmPoeClientId => 'Poe Client ID';

  @override
  String get llmPoePoints =>
      'Uses your Poe points. You can also enter a key manually.';

  @override
  String get llmPoeClientHelp =>
      'Choose Create client on Poe, then paste the Client ID below. No client secret is needed.';

  @override
  String get llmLoopbackUnavailable =>
      'Web cannot receive the localhost callback. Sign in using the Stroom app.';

  @override
  String get llmEmbeddedUnavailable =>
      'In-app sign-in is unavailable on this device.';

  @override
  String llmSubscriptionGateway(Object name) {
    return '$name subscription gateway';
  }

  @override
  String get llmSubscriptionGatewayGuide =>
      'Use a trusted server already connected to your account. Check billing there. Enter only the gateway key, never cookies or account tokens.';

  @override
  String get llmGatewayKey => 'Gateway key';

  @override
  String get llmGatewaySetup =>
      'Use a reachable HTTPS /v1 URL. Localhost means this device. On Web, allow the Stroom origin via CORS and avoid redirects. Disable paid fallback on the server. A listed model does not guarantee subscription access or quota.';

  @override
  String get llmClaudeCliGuide =>
      'Install native Claude Code in ~/.local/bin. Sign in through your default browser, then save. Text only, shared with your local Claude account.';

  @override
  String get llmAgyGuide =>
      'Install agy in ~/.local/bin. Sign in through your default browser, then save. Text only, shared across Antigravity entries.';

  @override
  String get llmCodeAssistGuide =>
      'Code Assist requires interactive Google sign-in in a desktop terminal. Text only.';

  @override
  String get llmGeminiCookieScope =>
      'These cookies may also grant access to other Google services. Stroom sends them only to gemini.google.com.';

  @override
  String get llmTwinMindRecovery =>
      'Use a refresh token for the same Firebase project and user. If the old credential cannot identify the user, add a new account.';

  @override
  String get llmCliWaiting => 'Complete sign-in in your browser…';

  @override
  String get llmCliDesktop =>
      'Local CLI sign-in requires Windows, macOS or Linux.';

  @override
  String get llmCliHelp => 'Show setup steps';

  @override
  String get llmCliSteps =>
      '1. Install Node 24 in ~/.local/bin and Gemini CLI 0.74.0 under ~/.stroom-gemini (see docs/google-cli.md).\n2. Open a fresh terminal (PowerShell on Windows) outside any project and paste the command.\n3. Choose Login with Google and follow the prompts. Close the terminal, check the CLI and save.';

  @override
  String get llmCliCopy => 'Copy login command';

  @override
  String get llmCliCopied => 'Command copied';

  @override
  String get llmCliFailed =>
      'Check the official installation and login, then try again.';

  @override
  String get llmCliCancel => 'Cancel sign-in';

  @override
  String get llmCliSuccess => 'Signed in. Save the account to use it.';

  @override
  String get llmClaudeCliChecking => 'Checking Claude Code sign-in…';

  @override
  String get llmClaudeCliCheck => 'Check Claude Code sign-in';

  @override
  String get llmClaudeCliReady => 'Claude Code is signed in.';

  @override
  String get llmCodingPlan => 'Coding Plan';

  @override
  String get llmApiRegion => 'API region';

  @override
  String get llmDomesticRegion => 'China';

  @override
  String get llmInternationalRegion => 'International';

  @override
  String get llmAccountAdd => 'Add account';

  @override
  String get llmAccountCapabilitySupported => 'Supported';

  @override
  String get llmAccountCapabilityUnknown => 'Unknown';

  @override
  String get llmAccountCapabilityUnsupported => 'Unsupported';

  @override
  String get llmAccountEditTitleEdit => 'Edit LLM account';

  @override
  String get llmAccountEmpty => 'No LLM accounts yet.';

  @override
  String get llmAccountForThisRequest => 'Account for this request';

  @override
  String get llmAccountOverrideFallbackNotice =>
      'The selected account is preferred for this turn. If it cannot be used, the model group may send the conversation and tool results to another member account.';

  @override
  String llmAccountGroupUsageSummary(String usage) {
    return 'Local model-group usage: $usage';
  }

  @override
  String get llmAccountLabel => 'Account';

  @override
  String get llmAccountMetricUnitUnknown => 'Unknown unit';

  @override
  String get llmAccountName => 'Account name';

  @override
  String llmAccountRecentError(Object error) {
    return 'Recent error: $error';
  }

  @override
  String get llmAccountRemainingQuotaLabel => 'Remaining quota:';

  @override
  String get llmAccountUiACPDoes =>
      'ACP does not provide a stable model catalog; use the official CLI\'s current default model.';

  @override
  String get llmAccountUiAIHorde => 'AI Horde uses fixed HTTPS Chat endpoint';

  @override
  String get llmAccountUiAIHordeAPI => 'AI Horde API Key (optional priority)';

  @override
  String get llmAccountUiAIHordeS =>
      'AI Horde\'s anonymous key or priority API Key is only sent to its fixed chat service endpoint.';

  @override
  String get llmAccountUiAPIKeys =>
      'API Keys can be added as multiple independent connections and polled through model groups. Anonymous mode only displays and calls confirmed free models; the account directory is not used.';

  @override
  String get llmAccountUiAWSAccess =>
      'AWS Access + Secret Key (Session Token optional)';

  @override
  String get llmAccountUiAWSBedrock =>
      'AWS Bedrock user-supplied static credentials';

  @override
  String get llmAccountUiAWSBuilder => 'AWS Builder ID OAuth Credentials JSON';

  @override
  String get llmAccountUiAWSDefault => 'AWS default credential chain';

  @override
  String get llmAccountUiAbilityUnknown => 'Ability unknown';

  @override
  String get llmAccountUiAbilityValues =>
      'Ability values can only be true or false.';

  @override
  String get llmAccountUiAccountAnd => 'Account and upstream model';

  @override
  String get llmAccountUiAccountDeletion => 'Account deletion failed.';

  @override
  String get llmAccountUiAccountSaving =>
      'Account saving failed. Please check your account information and secure storage status.';

  @override
  String get llmAccountUiAccountsCan =>
      'Accounts can participate in their model group routing.';

  @override
  String get llmAccountUiAddModel => 'Add model group';

  @override
  String get llmAccountUiAmazonQ => 'Amazon Q Developer Region';

  @override
  String get llmAccountUiAnonymousFree => 'Anonymous (free models only)';

  @override
  String get llmAccountUiAnonymousMode =>
      'Anonymous mode only allows openrouter/free. After connecting the account, you can use the models in the account directory.';

  @override
  String get llmAccountUiAuggieCLI =>
      'Auggie CLI model list did not return catalog; fixed model catalog retained.';

  @override
  String get llmAccountUiAuggieCLIIs => 'Auggie CLI is installed and running.';

  @override
  String get llmAccountUiAvailableModels =>
      'Available models depend on Openference account plan; offline model catalog does not imply authorization.';

  @override
  String get llmAccountUiCalendarTime => 'calendar time zone';

  @override
  String get llmAccountUiCalendarWindow => 'calendar window';

  @override
  String get llmAccountUiChatAdapterDoes =>
      'ChatAdapter does not currently support this connector.';

  @override
  String get llmAccountUiChatAdapterDoesNot =>
      'ChatAdapter does not currently support this connector; after saving, the account\'s model group will not appear in the chat and Task Flow model selectors.';

  @override
  String get llmAccountUiCheckLocal => 'Check local Codex CLI login status';

  @override
  String get llmAccountUiClineUses => 'Cline uses fixed service endpoints';

  @override
  String get llmAccountUiCloudflareWorkers =>
      'Cloudflare Workers AI only provides a catalog of verified fixed models.';

  @override
  String get llmAccountUiCodeBuddyDomestic => 'CodeBuddy Domestic Device OAuth';

  @override
  String get llmAccountUiCodeBuddyInternational =>
      'CodeBuddy International Device OAuth';

  @override
  String get llmAccountUiCodeReview => 'Code review quota remaining';

  @override
  String get llmAccountUiCodexCLI => 'Codex CLI is logged in and ready to run.';

  @override
  String get llmAccountUiCommandCode =>
      'Command Code model capabilities can only be declared by upstream directories.';

  @override
  String get llmAccountUiConcurrencyLimit => 'Concurrency limit';

  @override
  String get llmAccountUiConnectionStatus => 'Connection status unknown';

  @override
  String get llmAccountUiConnectionStatusText => 'connection status';

  @override
  String get llmAccountUiCopyThe =>
      'Copy the full path to the devin executable file from the official Devin installation location.';

  @override
  String get llmAccountUiCurrentModel => 'Current model group';

  @override
  String get llmAccountUiCustomOpenAI => 'Custom OpenAI compatible endpoint';

  @override
  String get llmAccountUiDailyQuota => 'Daily quota remaining';

  @override
  String get llmAccountUiDailyText => 'daily';

  @override
  String get llmAccountUiDayWindow => 'day window';

  @override
  String get llmAccountUiDefaultAPI => 'Default API protocol';

  @override
  String get llmAccountUiDeleteModel => 'Delete model group';

  @override
  String get llmAccountUiEachCline =>
      'Each Cline API Key needs to be saved as an independent account. The model catalog is refreshed separately by Cline or ClinePass; the catalog itself does not mean that the account has subscription authorization.';

  @override
  String get llmAccountUiEndpointAddress =>
      'Endpoint address (fill in if required by the connector)';

  @override
  String get llmAccountUiEnterAzure =>
      'Enter Azure OpenAI resource or Azure AI Foundry host; deployment and version are configured separately.';

  @override
  String get llmAccountUiFailedTo =>
      'Failed to read the model directory, please check the account authentication and connection settings.';

  @override
  String get llmAccountSaved => 'Account saved';

  @override
  String get llmAccountOptions => 'Name, models and connection settings';

  @override
  String get llmAccountCatalogRefreshed => 'Model catalog refreshed';

  @override
  String get llmAccountSyncFailed =>
      'Account saved, but synchronization failed. Check your settings.';

  @override
  String get llmAccountUiFindThe =>
      'Find the Account ID on the right side of the Cloudflare Dashboard.';

  @override
  String get llmAccountUiFixedHTTPS =>
      'Fixed HTTPS API endpoint using Command Code.';

  @override
  String get llmAccountUiFixedHTTPSChat =>
      'Fixed HTTPS Chat Completions endpoint using Cline.';

  @override
  String get llmAccountUiFixedHTTPSEndpoint =>
      'Fixed HTTPS endpoint using Kilo Code model gateway.';

  @override
  String get llmAccountUiFixedService => 'Fixed service endpoint';

  @override
  String get llmAccountUiFixedValue => 'fixed value';

  @override
  String get llmAccountUiForExample => 'For example Asia/Taipei or UTC';

  @override
  String get llmAccountUiGetThe =>
      'Get the User API Key (crsr_… or grok_…) from cursor.com/dashboard/api. Cursor IDE login will not be read.';

  @override
  String get llmAccountUiGitHubEnterprise =>
      'GitHub Enterprise Cloud or Server must have Copilot enabled and allow device OAuth. Use the HTTPS instance address; the OAuth application client ID can be provided by the administrator, or left blank to use the public client ID.';

  @override
  String get llmAccountUiGitLabUser => 'GitLab User Settings → Applications';

  @override
  String get llmAccountUiGoogleCloud => 'Google Cloud project ID';

  @override
  String get llmAccountUiGoogleService => 'Google service account';

  @override
  String get llmAccountUiGrokBuild =>
      'Grok Build only opens catalogs of verified subscription models.';

  @override
  String get llmAccountUiGroupMembers =>
      'Group members under the same model reference must use the same chat protocol.';

  @override
  String get llmAccountUiHourWindow => '5 hour window';

  @override
  String get llmAccountUiHoursText => '5 hours';

  @override
  String get llmAccountUiIHave =>
      'I have installed and trusted this executable from Devin official channels';

  @override
  String get llmAccountUiImportAPI => 'Import API credentials from Zed';

  @override
  String get llmAccountUiImportThis => 'Import this account';

  @override
  String get llmAccountUiInheritAccount => 'Inherit account default agreement';

  @override
  String get llmAccountUiInsufficientUpstream => 'Insufficient upstream quota';

  @override
  String get llmAccountUiKeepChecking => 'Keep checking';

  @override
  String get llmAccountUiKiloCodeDevice => 'Kilo Code Device OAuth';

  @override
  String get llmAccountUiKiloCodeUses =>
      'Kilo Code uses fixed service endpoints';

  @override
  String get llmAccountUiKimiCodeAccounts =>
      'Kimi Code accounts can only use verified Coding Plan models.';

  @override
  String get llmAccountUiKimiCodeCLI =>
      'Kimi Code CLI only opens the verified Coding Plan model directory.';

  @override
  String get llmAccountUiLLMAccount => 'LLM account and model group';

  @override
  String get llmAccountUiLeastUsed => 'least used';

  @override
  String get llmAccountUiLeaveBlank =>
      'Leave blank to use the official model catalog and API endpoints for this account type.';

  @override
  String get llmAccountUiLeaveBlankTo =>
      'Leave blank to retain current security credentials';

  @override
  String get llmAccountUiLeaveBlankToIndicate =>
      'Leave blank to indicate no restriction; account and model group are configured separately.';

  @override
  String get llmAccountUiLegacyAI => 'Legacy AI Studio relay (discontinued)';

  @override
  String get llmAccountUiLegacyAIStudio =>
      'Legacy AI Studio web session connections have been retired, please use API Key or supported OAuth instead.';

  @override
  String get llmAccountUiLocalModel => 'Local model reference ID';

  @override
  String get llmAccountUiLocalObservationUsage =>
      'Local observation usage is unknown (routing record cannot be read)';

  @override
  String get llmAccountUiLocalReferences =>
      'Local references are used for compatibility with existing session model IDs; account members will only participate in selection within this stable group.';

  @override
  String get llmAccountUiLocalStatistics =>
      'Local statistics for the last 62 days do not represent account balance.';

  @override
  String get llmAccountUiLogBack => 'Log back into the official Devin CLI';

  @override
  String get llmAccountUiMacOSDenied =>
      'If macOS denies a keychain request, that entry is skipped.';

  @override
  String get llmAccountUiMacOSMay =>
      'macOS may ask, item by item, whether to allow Stroom to check for matching keychain entries when generating an importable manifest.';

  @override
  String get llmAccountUiMainWindow => 'Main window balance remaining';

  @override
  String get llmAccountUiModelAPI => 'Model API protocol';

  @override
  String get llmAccountUiModelGroup => 'Model group deletion failed.';

  @override
  String get llmAccountUiModelGroupLocal =>
      'Model group local cumulative usage: unknown';

  @override
  String get llmAccountUiModelGroupLocalCumulative =>
      'Model group local cumulative usage: unknown (routing record cannot be read)';

  @override
  String get llmAccountUiModelGroupName => 'Model group name';

  @override
  String get llmAccountUiModelID =>
      'Model ID and context length come from a fixed catalog; other capabilities remain unknown.';

  @override
  String get llmAccountUiModelTo => 'model to configure';

  @override
  String get llmAccountUiModelsAndCapabilities =>
      'Models and capabilities come from the upstream directory; above for each model, select the API protocols it declares to support.';

  @override
  String get llmAccountUiModelsCome =>
      'Models come from the Kilo Code directory; API Key and Device OAuth use their own saved credentials.';

  @override
  String get llmAccountUiModelsComeFrom =>
      'Models come from Cline\'s Chat Completions catalog; availability is determined by corresponding account and subscription.';

  @override
  String get llmAccountUiMonthWindow => 'month window';

  @override
  String get llmAccountUiMonthlyQuota => 'Monthly quota remaining';

  @override
  String get llmAccountUiMonthlyText => 'monthly';

  @override
  String get llmAccountUiNativeCompatible =>
      'Native compatible endpoint, no credentials';

  @override
  String get llmAccountUiNoAPI =>
      'No API key is required; the optional key is used for identification only.';

  @override
  String get llmAccountUiNoCertification => 'No authentication';

  @override
  String get llmAccountUiNoLocal => 'No local records (last 62 days)';

  @override
  String get llmAccountUiNoReadable =>
      'No readable Zed OpenAI, Anthropic, Google, Mistral or xAI credentials found.';

  @override
  String get llmAccountUiOfficialDevin =>
      'Official Devin CLI independent login';

  @override
  String get llmAccountUiOfficialDevinCLI =>
      'Official Devin CLI executable absolute path';

  @override
  String get llmAccountUiOldSession => 'Old session reference required member';

  @override
  String get llmAccountUiOnePer =>
      'One per line: model ID, streaming, vision, tools';

  @override
  String get llmAccountUiOnlyLaunch =>
      'Only launch the official devin CLI. The login configuration is saved in the Stroom application directory independent of this account; the host Devin login or API key will not be read.';

  @override
  String get llmAccountUiOnlySaved =>
      'Only saved in platform secure storage; can be left blank for public clients.';

  @override
  String get llmAccountUiOnlyStored =>
      'Only stored in platform secure storage.';

  @override
  String get llmAccountUiPasteCloud => 'Paste Cloud-IDE-JWT';

  @override
  String get llmAccountUiPasteThe =>
      'Paste the JWT itself or the complete “Cloud-IDE-JWT <token>” request header value. Import tokens are not automatically refreshed; credentials for in-app Trae logins are automatically refreshed when they expire.';

  @override
  String get llmAccountUiPercentageText => 'Percentage';

  @override
  String get llmAccountUiPleaseAdd =>
      'Please add models to your account first, and then create a model group.';

  @override
  String get llmAccountUiPleaseConfirm =>
      'Please confirm that this executable file comes from Devin official installation channel.';

  @override
  String get llmAccountUiPleaseEnter => 'Please enter an account name.';

  @override
  String get llmAccountUiPleaseEnterA =>
      'Please enter a valid HTTPS Qoder OAuth admin endpoint.';

  @override
  String get llmAccountUiPleaseEnterAValid =>
      'Please enter a valid Azure HTTPS resource host, deployment ID, and API version.';

  @override
  String get llmAccountUiPleaseEnterAValidAmazon =>
      'Please enter a valid Amazon Q OAuth credentials JSON and supported region.';

  @override
  String get llmAccountUiPleaseEnterAValidCloudflare =>
      'Please enter a valid Cloudflare Account ID.';

  @override
  String get llmAccountUiPleaseEnterAValidGitHub =>
      'Please enter a valid GitHub Enterprise HTTPS instance address.';

  @override
  String get llmAccountUiPleaseEnterQODER =>
      'Please enter QODER_OAUTH_CLIENT_ID and client secret.';

  @override
  String get llmAccountUiPleaseEnterThe =>
      'Please enter the Cursor User API Key starting with crsr_.';

  @override
  String get llmAccountUiPleaseEnterTheAmazon =>
      'Please enter the Amazon Q credentials JSON containing the AWS Builder ID refresh token.';

  @override
  String get llmAccountUiPleaseEnterYour =>
      'Please enter your GitLab Duo OAuth client ID.';

  @override
  String get llmAccountUiPleaseFill =>
      'Please fill in the full path to the official Devin CLI executable.';

  @override
  String get llmAccountUiPleaseProvide =>
      'Please provide the Google OAuth Desktop client ID and corresponding client secret.';

  @override
  String get llmAccountUiPleaseRefresh =>
      'Please refresh the model directory first and select the protocol in its supportedApiProtocols.';

  @override
  String get llmAccountUiPleaseSelect =>
      'Please select a supported authentication method before saving this account.';

  @override
  String get llmAccountUiPollingText => 'polling';

  @override
  String get llmAccountUiPrioritizeConsumption =>
      'Prioritize consumption of lower balances';

  @override
  String get llmAccountUiPrioritizeHigher => 'Prioritize higher balances';

  @override
  String get llmAccountUiQoderAdministrator =>
      'Qoder administrator configures OAuth';

  @override
  String get llmAccountUiQuotaAnd => 'Quota and Concurrency Strategy';

  @override
  String get llmAccountUiQuotaAndFallback => 'Quota and fallback strategy';

  @override
  String get llmAccountUiQuotaAndUsage =>
      'Quota and usage limit must be non-negative; percentage cannot exceed 100.';

  @override
  String get llmAccountUiQwenCloud => 'Qwen Cloud region ID';

  @override
  String get llmAccountUiReadyText => 'Ready';

  @override
  String get llmAccountUiRefreshModel => 'Refresh model directory';

  @override
  String get llmAccountUiRemoveMember => 'Remove member';

  @override
  String get llmAccountUiRequestCanceled => 'Request canceled';

  @override
  String get llmAccountUiRequestText => 'Request';

  @override
  String get llmAccountUiRetrustCurrent =>
      'Retrust current CLI executable and update SHA-256';

  @override
  String get llmAccountUiRollingWindow => 'rolling window';

  @override
  String get llmAccountUiSOLOUses =>
      'SOLO uses a fixed Trae service endpoint; only send Cloud-IDE-JWT to that endpoint. Pasted tokens will need to be re-entered approximately 14 days later.';

  @override
  String get llmAccountUiSameConnector => 'Same connector account';

  @override
  String get llmAccountUiSamePriority => 'Same priority selection';

  @override
  String get llmAccountUiSavedIn => 'Saved in platform secure storage';

  @override
  String get llmAccountUiServiceAccount => 'Service account JSON';

  @override
  String get llmAccountUiSessionToken => 'session token';

  @override
  String get llmAccountUiStroomDevin =>
      'Stroom Devin CLI login configuration created separately for this account';

  @override
  String get llmAccountUiStroomFixes =>
      'Stroom fixes the SHA-256 of the current file; refuses to start if the file is changed.';

  @override
  String get llmAccountUiSubmitTo =>
      'Submit to platform secure storage only; leave blank to preserve existing OAuth client secret.';

  @override
  String get llmAccountUiSubscribeTo => 'Subscribe to OAuth';

  @override
  String get llmAccountUiSuspendedText => 'Suspended';

  @override
  String get llmAccountUiTestThe => 'Test the local Auggie CLI';

  @override
  String get llmAccountUiTheAbility =>
      'The ability is explicitly declared; use vision=false to explicitly disable it, and leave it unknown if not filled in.';

  @override
  String get llmAccountUiTheAccount =>
      'The account has been deleted, but the cleanup of the old configuration failed.';

  @override
  String get llmAccountUiTheAccountHas =>
      'The account has been suspended and will not participate in routing.';

  @override
  String get llmAccountUiTheAccountNeeds =>
      'The account needs to be re-authenticated before it can participate in routing.';

  @override
  String get llmAccountUiTheAccountOr =>
      'The account or model group cannot be read.';

  @override
  String get llmAccountUiTheAccountWas =>
      'The account was deleted, but the OAuth revocation failed. Please go to the provider account settings to revoke the authorization.';

  @override
  String get llmAccountUiTheCalendar =>
      'The calendar window needs to be filled in with the time zone.';

  @override
  String get llmAccountUiTheConcurrency =>
      'The concurrency upper limit must be a positive integer, or left blank to indicate no limit.';

  @override
  String get llmAccountUiTheConnection =>
      'The connection status is unknown; the route can still try to request, please update the status according to the request result.';

  @override
  String get llmAccountUiTheCorresponding =>
      'The corresponding members and local reference IDs of the old session model references need to be retained.';

  @override
  String get llmAccountUiTheDeployment =>
      'The deployment ID will be used as the account\'s unique upstream model ID.';

  @override
  String get llmAccountUiTheLegacyAI =>
      'The legacy AI Studio web session connection has been retired. Please select an API Key or a supported OAuth and reauthorize.';

  @override
  String get llmAccountUiTheModel =>
      'The model group failed to save. Please confirm that the corresponding upstream model exists in the member account.';

  @override
  String get llmAccountUiTheModelDirectory =>
      'The model directory can be refreshed after saving the account and modifications.';

  @override
  String get llmAccountUiTheModelGroup =>
      'The model group currently has no members.';

  @override
  String get llmAccountUiTheOptional =>
      'The optional AI Horde API Key only increases the queuing priority (kudos) and does not increase model permissions. Select \"No authentication\" to use anonymous mode.';

  @override
  String get llmAccountUiTheRemaining =>
      'The remaining amount of the sub-window';

  @override
  String get llmAccountUiTheRouting => 'The routing policy failed to be saved.';

  @override
  String get llmAccountUiTheSelected =>
      'The selected CLI path is invalid or not executable.';

  @override
  String get llmAccountUiThereAre => 'There are no routable account members';

  @override
  String get llmAccountUiThisAccount =>
      'This account\'s model group will not appear in chat and Task Flow model selectors.';

  @override
  String get llmAccountUiThisStep =>
      'This step will not save the account; you still need to confirm the accounts you want to import one by one later.';

  @override
  String get llmAccountUiTraeThe =>
      'Trae The login is not completed, please try again or use Cloud-IDE-JWT to import manually.';

  @override
  String get llmAccountUiUnableTo =>
      'Unable to read system keychain. Please check your system keychain access permissions and try again.';

  @override
  String get llmAccountUiUncloseAIUses =>
      'UncloseAI uses fixed OpenAI Chat Completions endpoint';

  @override
  String get llmAccountUiUnitText => 'unit';

  @override
  String get llmAccountUiUpstreamConnection => 'Upstream connection failed';

  @override
  String get llmAccountUiUpstreamModels => 'Upstream models and capabilities';

  @override
  String get llmAccountUiUpstreamRejects => 'Upstream rejects request';

  @override
  String get llmAccountUiUpstreamRequest => 'Upstream request failed';

  @override
  String get llmAccountUiUpstreamRequests => 'Upstream requests are limited';

  @override
  String get llmAccountUiUpstreamService => 'Upstream service error';

  @override
  String get llmAccountUiUseThe =>
      'Use the native Codex CLI. Please run codex login in the terminal first; Stroom does not read or save CLI login data.';

  @override
  String get llmAccountUiUseTheNative =>
      'Use the native ZCode app-server and GLM Coding Plan. Please log in in the official ZCode app first if needed; Stroom does not read or save ZCode login data.';

  @override
  String get llmAccountUiUsingThe =>
      'Using the AWS default credential chain for the run environment';

  @override
  String get llmAccountUiVertexAI =>
      'Vertex AI Partners requires a valid Google Cloud project and a service account with permissions; Express API Key only supports Gemini.';

  @override
  String get llmAccountUiVertexAIPartners =>
      'Vertex AI Partners requires a valid project ID; the service account can be read from JSON, and the API Key must be bound to the project.';

  @override
  String get llmAccountUiWeeklyQuota => 'Weekly quota remaining';

  @override
  String get llmAccountUiWeeklyText => 'weekly';

  @override
  String get llmAccountUiWeeklyWindow => 'weekly window';

  @override
  String get llmAccountUiWorkBuddyCLI => 'WorkBuddy CLI Device OAuth';

  @override
  String get llmAccountUsageRemainingLabel => 'Remaining';

  @override
  String get llmAccountUsageTotalLabel => 'Total';

  @override
  String get llmAccountUsageUsedLabel => 'Used';

  @override
  String get llmAccountUseModelGroup => 'Use model group routing';

  @override
  String get llmAccountsTab => 'Accounts';

  @override
  String get llmAddMember => 'Add member';

  @override
  String get llmAddModelGroupMemberTitle => 'Add model-group member';

  @override
  String get llmAzureApiVersionLabel => 'Azure API version';

  @override
  String get llmAzureDeploymentIdLabel => 'Azure deployment ID';

  @override
  String get llmAzureApiVersionHelp =>
      'The default follows the Azure model catalog configuration.';

  @override
  String get llmCancel => 'Cancel';

  @override
  String llmCliReady(Object cli) {
    return '$cli CLI is installed and ready.';
  }

  @override
  String get llmCloudflareAccountIdLabel => 'Cloudflare account ID';

  @override
  String get llmConcurrencyLimitLabel => 'Concurrency limit';

  @override
  String llmConfirmDeleteAccount(String account) {
    return 'Delete “$account” and remove the account from model groups?';
  }

  @override
  String llmConfirmDeleteModelGroup(String group) {
    return 'Delete routing for “$group”? Existing conversation model references will not be changed.';
  }

  @override
  String get llmConnectionStatusLabel => 'Connection status';

  @override
  String get llmDelete => 'Delete';

  @override
  String get llmEdit => 'Edit';

  @override
  String get llmFallbackScopeLabel => 'Cross-account fallback scope';

  @override
  String llmImportStoppedAfterLegacySyncFailure(int count) {
    return 'Imported $count account(s), but syncing the legacy configuration failed.';
  }

  @override
  String llmImportedAccounts(Object count) {
    return 'Safely imported $count provider accounts.';
  }

  @override
  String get llmKeepLegacyGroup => 'Keep model group for older conversations';

  @override
  String llmKeychainImportAccountSource(String account, String provider) {
    return 'Import “$account” from the local keychain into a Stroom $provider API account.';
  }

  @override
  String get llmKeychainImportExistingAccountNotice =>
      'This updates the Stroom account key and keeps its name, models, and routing settings.';

  @override
  String get llmKeychainImportSecurityNote =>
      'After you confirm, Stroom rereads and verifies the credential. The key is never shown in the interface.';

  @override
  String get llmLastAttemptedAccount => 'Last account attempted';

  @override
  String get llmLocalObservedUsageHeading => 'Locally observed usage';

  @override
  String get llmMembersHeading => 'Members';

  @override
  String get llmModelApiProtocolLabel => 'Model API protocol';

  @override
  String get llmModelGroupSettings => 'Model group settings';

  @override
  String get llmModelGroupsTab => 'Model groups';

  @override
  String get llmModelsCapabilitiesHeading => 'Models and capabilities';

  @override
  String llmNoAccountCanProcessModel(String model) {
    return 'No account can handle $model.';
  }

  @override
  String get llmNoModelGroups => 'No model groups yet.';

  @override
  String get llmNoModelsConfigured => 'No models configured';

  @override
  String get llmOpenferenceCatalogNote =>
      'Available models depend on the Openference account plan. An offline catalog does not grant access.';

  @override
  String get llmPriorityTierLabel => 'Priority tier';

  @override
  String llmPriorityTierValue(int tier) {
    return 'Tier $tier';
  }

  @override
  String get llmQwenCloudRegionHelp =>
      'The API key is tied to a region. Supported: ap-southeast-1, cn-beijing, eu-central-1, cn-hongkong, ap-northeast-1, us-east-1.';

  @override
  String get llmRemainingQuotaFloorLabel => 'Minimum remaining quota';

  @override
  String get llmRequestUsedAccount => 'This request used account';

  @override
  String get llmRouteDecisionAccountIdInvalid => 'Invalid account ID';

  @override
  String get llmRouteDecisionAccountMissing => 'Account deleted';

  @override
  String get llmRouteDecisionAccountUnavailable =>
      'Account has been suspended or needs to be re-authenticated';

  @override
  String get llmRouteDecisionBalanceAtOrBelowReserve =>
      'The balance has reached or fallen below the reserve line';

  @override
  String get llmRouteDecisionBalanceUnknownOrIncomparable =>
      'Quota unknown or units of measurement not comparable';

  @override
  String get llmRouteDecisionCapabilityMismatch =>
      'The account model does not support the capabilities required for this request';

  @override
  String get llmRouteDecisionConcurrencyLimit =>
      'The account or model group has reached the concurrency limit';

  @override
  String get llmRouteDecisionConnectionUnknown => 'Connection status unknown';

  @override
  String get llmRouteDecisionConnectorProtocolIncompatible =>
      'The connector protocol does not apply to this chat model';

  @override
  String get llmRouteDecisionConversationIdInvalid =>
      'Invalid conversation ID; session affinity not used';

  @override
  String get llmRouteDecisionCooldown =>
      'The account is still in the fault cooldown period';

  @override
  String get llmRouteDecisionExplicitAccountSelection =>
      'Route according to the account selected by the user';

  @override
  String get llmRouteDecisionFallbackScope =>
      'The fallback range does not allow switching to this connector';

  @override
  String get llmRouteDecisionInvalidWindowTimezone =>
      'Invalid quota window time zone configuration';

  @override
  String get llmRouteDecisionModelGroupAmbiguous =>
      'This model is associated with multiple model groups at the same time';

  @override
  String get llmRouteDecisionModelGroupMissing =>
      'No stable model group found for this model';

  @override
  String get llmRouteDecisionModelMappingMismatch =>
      'The account is not mapped to the selected model';

  @override
  String get llmRouteDecisionModelNotMapped =>
      'The corresponding upstream model cannot be found in the account';

  @override
  String get llmRouteDecisionRequestCancelled => 'Request canceled';

  @override
  String get llmRouteDecisionRequestConnection =>
      'Failed to connect to upstream';

  @override
  String get llmRouteDecisionRequestInvalidRequest =>
      'Upstream rejected the request parameters';

  @override
  String get llmRouteDecisionRequestOther => 'Upstream request failed';

  @override
  String get llmRouteDecisionRequestQuotaExhausted =>
      'Upstream reports that the quota has been exhausted';

  @override
  String get llmRouteDecisionRequestRateLimited => 'Upstream flow control';

  @override
  String get llmRouteDecisionRequestServer => 'Upstream service error';

  @override
  String get llmRouteDecisionReserveBalanceUnknown =>
      'The remaining limit is unknown, so the reserve line cannot be determined';

  @override
  String get llmRouteDecisionReserveFloor =>
      'The remaining quota is below the reserve line';

  @override
  String get llmRouteDecisionReserveFloorReached =>
      'The remaining credit limit is below the reserve line';

  @override
  String get llmRouteDecisionReserveInFlightUsageUnknown =>
      'The usage of requests in progress is unknown, so the reserve line cannot be determined.';

  @override
  String get llmRouteDecisionReserveTotalUnknown =>
      'The total quota amount is unknown, so the reserve line cannot be calculated';

  @override
  String get llmRouteDecisionReserveTotalUnknownOrIncomparable =>
      'Total limit amount is unknown or not comparable';

  @override
  String get llmRouteDecisionReserveUnitUnknownOrIncomparable =>
      'The unit of measurement for the reserve line is unknown or not comparable';

  @override
  String get llmRouteDecisionReserveUsageEstimateUnknown =>
      'The estimated request usage is unknown, so the reserve line cannot be determined.';

  @override
  String get llmRouteDecisionSelectedAccountOutsideGroup =>
      'The selected account does not belong to the current model group';

  @override
  String get llmRouteDecisionSessionAffinity =>
      'Use the most recent successful account from this conversation';

  @override
  String get llmRouteDecisionSessionAffinityPersistenceFailed =>
      'Account continuity could not be saved this time';

  @override
  String get llmRouteDecisionUsageCeiling => 'Usage limit reached';

  @override
  String get llmRouteDecisionUsageCeilingReached => 'Usage limit reached';

  @override
  String get llmRouteDecisionUsageCeilingTotalUnknown =>
      'The total amount used is unknown, so the upper limit cannot be determined';

  @override
  String get llmRouteDecisionUsageEstimateUnknown =>
      'The estimated usage of the request is unknown, and the upper limit cannot be determined';

  @override
  String get llmRouteDecisionUsageInFlightUnknown =>
      'The usage of the request in progress is unknown, and the upper limit cannot be determined';

  @override
  String get llmRouteDecisionUsageSourceMismatch =>
      'The usage amount does not match the data source of the quota';

  @override
  String get llmRouteDecisionUsageUnitMismatch =>
      'Usage measurement units do not match';

  @override
  String get llmRouteDecisionUsageUnknown =>
      'Usage unknown, unable to determine limit';

  @override
  String llmRoutingPolicyTitle(Object target) {
    return 'Routing policy for $target';
  }

  @override
  String get llmSamePrioritySelectionLabel =>
      'Selection among same-priority accounts';

  @override
  String get llmSave => 'Save';

  @override
  String get llmSaveBeforeModelRefresh =>
      'After saving, refresh the model list from your account.';

  @override
  String get llmSavePolicy => 'Save policy';

  @override
  String llmTestLocalCli(Object cli) {
    return 'Test local $cli CLI';
  }

  @override
  String get llmTypeLabel => 'Type';

  @override
  String get llmUpstreamModelLabel => 'Upstream model';

  @override
  String get llmUsageQuotaHeading => 'Usage and quota';

  @override
  String get llmValueLabel => 'Value';

  @override
  String get llmWindowModeLabel => 'Window mode';

  @override
  String get llmWindowUsageCeilingLabel => 'Window usage ceiling';

  @override
  String get llmAccountUiEditAccount => 'Edit account settings';

  @override
  String llmGroupMemberCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count members',
      one: '1 member',
      zero: 'No members',
    );
    return '$_temp0';
  }

  @override
  String get llmAccountUiModelName => 'Model name';

  @override
  String get llmAccountUiRemainingQuota => 'Remaining quota';

  @override
  String get llmAccountUiCatalogSource => 'Catalog source';

  @override
  String get llmAccountUiInheritProtocol => 'Inherit account default';

  @override
  String get llmGroupNeedsAttention => 'A member needs attention';

  @override
  String get llmAccountUiManageCatalog => 'Manage catalog';

  @override
  String get llmAccountUiEditModel => 'Edit model';

  @override
  String get llmAccountUiPause => 'Pause account';

  @override
  String get llmAccountUiResume => 'Resume account';

  @override
  String get llmAccountUiSearchModels => 'Search models';

  @override
  String get llmAccountUiSearchModelsHint => 'Name or upstream ID';

  @override
  String get llmAccountUiCatalogGuidance =>
      'Provider catalog entries can be refreshed; local model settings remain editable.';

  @override
  String get llmAccountUiManualGuidance =>
      'Manual model entries can be managed in the catalog editor.';

  @override
  String get llmAccountUiNoMatchingModels => 'No matching models.';

  @override
  String get llmAccountUiDuplicateAlias =>
      'This account already uses that local model reference in this group.';

  @override
  String get llmAccountCapabilityChat => 'Chat';

  @override
  String get llmAccountCapabilityVision => 'Vision';

  @override
  String get llmAccountCapabilityTools => 'Tools';

  @override
  String get llmAccountCapabilityReasoning => 'Reasoning';

  @override
  String get llmAccountCapabilityAudio => 'Audio';

  @override
  String get llmAccountCapabilityStreaming => 'Streaming';

  @override
  String get llmAccountCapabilityTextOnly => 'Text only';

  @override
  String get llmAccountUiSupportedProtocols => 'Supported protocols';

  @override
  String get llmAccountUiSetupToken => 'Setup token';

  @override
  String get llmAccountUiPersonalAccessToken => 'Personal access token';

  @override
  String get siwcWelcomeTitle => 'You’re using your ChatGPT plan';

  @override
  String get siwcWelcomeMessage =>
      'Eligible AI requests in Stroom use the ChatGPT plan for this account. Manage plan usage and limits in ChatGPT settings.';

  @override
  String get siwcWelcomeDismiss => 'Got it';

  @override
  String get siwcManageUsage => 'Manage usage';

  @override
  String get siwcManageUsageFailed =>
      'Could not open ChatGPT usage settings. Please try again.';

  @override
  String get llmChatGptSignInGuide =>
      'Use your ChatGPT subscription allowance without an API key. Sign in and approve access in the browser. Keep Stroom open so it can save your account automatically.';

  @override
  String get llmChatGptSubscription => 'ChatGPT subscription';

  @override
  String get llmLocalCodexCli => 'Local Codex CLI';

  @override
  String get llmAccountUiLocalCliUnavailable =>
      'Requires a local CLI on desktop; not available on web or mobile.';

  @override
  String llmAccountUiLocalCliAlternative(String alternative) {
    return 'Use $alternative instead';
  }

  @override
  String llmAccountUiLocalCliCurrentAction(String action) {
    return 'Current action: $action';
  }

  @override
  String llmAccountUiLocalCliExpected(String result) {
    return 'Expected: $result';
  }

  @override
  String llmAccountUiLocalCliRecovery(String recovery) {
    return 'If it fails: $recovery';
  }

  @override
  String get llmAccountUiLocalCliStepPrepare => 'Prepare the local CLI';

  @override
  String get llmAccountUiLocalCliStepConnect => 'Connect in Stroom';

  @override
  String get llmAccountUiLocalCliExpectedReady =>
      'The account is saved and Stroom can start the local CLI.';

  @override
  String get llmAccountUiLocalCliRecoverySteps =>
      'Confirm the official CLI is installed and signed in, then retry the check or save the account.';

  @override
  String get llmAccountUiLocalCliStepActionPrepare =>
      'Install and sign in from the official app or terminal.';

  @override
  String get llmAccountUiLocalCliStepActionConnect =>
      'Save the account; run its check button first when available.';

  @override
  String get llmAccountUiLocalCliPrepared =>
      'The local CLI is ready for Stroom to launch on this desktop.';

  @override
  String get llmAccountUiLocalCliAuggiePreparation =>
      'Install Auggie CLI and sign in with `auggie login`; use Test below after saving the account.';

  @override
  String get llmAccountUiLocalCliDevinPreparation =>
      'Install the official Devin CLI, enter its full path below, and confirm that you trust the executable.';

  @override
  String get llmAccountUiLocalCliDevinConnectAction =>
      'New account: save to start its isolated login. Existing account: select Reconnect official Devin CLI, then save.';

  @override
  String get llmAccountUiLocalCliDevinRecovery =>
      'Check the executable path and trust setting below, then save again; for an existing account, enable reconnect first.';

  @override
  String get llmAccountUiQoderPatPreparation =>
      'Create a Qoder Personal Access Token in the official Qoder account settings and copy the token beginning with pt-. Keep it private.';

  @override
  String get llmAccountUiQoderPatPrepared =>
      'You have a private Qoder token that starts with pt-.';

  @override
  String get llmAccountUiQoderPatConnectAction =>
      'Enter the pt- token in the Qoder PAT field below, then save the account.';

  @override
  String get llmAccountUiQoderPatExpectedReady =>
      'The saved token is ready for Qoder requests through the local qodercli.';

  @override
  String get llmAccountUiQoderPatRecovery =>
      'If the token is rejected, create a new pt- token in Qoder and replace the saved token.';

  @override
  String get llmAccountUiQoderPatDetails =>
      'Requests use the local qodercli, support text chat only, and can take up to 45 seconds.';

  @override
  String get llmAccountGuidePrepare => 'Prepare';

  @override
  String get llmAccountGuideConnect => 'Enter and save';

  @override
  String get llmAccountGuideVerify => 'Verify models';

  @override
  String get llmAccountGuideAnonymous =>
      'This mode needs no credential; only confirmed free models are available.';

  @override
  String get llmAccountGuideJson =>
      'Download the matching service-account or cloud credential JSON from your provider’s cloud console.';

  @override
  String get llmAccountGuideFillAndSave =>
      'Fill the required fields above and save. Secrets are kept in platform secure storage. Changing authentication method clears the unsaved credential draft.';

  @override
  String get llmAccountGuideModelRecovery =>
      'Save first, then refresh the model catalog. If discovery fails, check the base URL, protocol, region, key permissions and model access; correct the fields and retry, or enter model IDs manually.';

  @override
  String get llmAccountGuideAzureModelRecovery =>
      'Save first, then check that the Azure host and API version match your resource and that the key can use the deployment. This connector uses the deployment ID as its model. If verification fails, correct the host, deployment ID, API version, or permissions and retry.';

  @override
  String get llmAccountGuideOpenConsole => 'Open official key console';

  @override
  String get llmAccountGuidePaste => 'Paste';

  @override
  String get llmAccountGuideChooseJson => 'Choose JSON file';

  @override
  String get llmAccountGuideInvalidJson =>
      'Credential content is not valid JSON for this authentication method.';

  @override
  String get llmAccountGuideClipboardFailed =>
      'Could not read the clipboard. Copy the credential again and try Paste.';

  @override
  String get llmAccountGuideJsonImportFailed =>
      'Could not read that JSON file. Choose another file or paste the JSON.';

  @override
  String get llmAccountGuideOpenLinkFailed =>
      'Could not open the provider console. Try opening its official address in a browser.';

  @override
  String get llmAccountGoogleClientId => 'Google OAuth Desktop client ID';

  @override
  String get llmAccountGoogleClientSecret => 'Google OAuth client secret';

  @override
  String get llmAccountGitHubEnterpriseClientId =>
      'GitHub Enterprise OAuth client ID (optional)';

  @override
  String get llmAccountGitLabClientId => 'GitLab Duo OAuth client ID';

  @override
  String get llmAccountGitLabClientSecret => 'GitLab Duo OAuth client secret';

  @override
  String get llmAccountGuideCookie =>
      'Only use a trusted API that accepts Cookie directly. Paste the value manually (for example, sid=abc). Stroom won’t open a website or renew the Cookie.';

  @override
  String get llmAccountGuideCookieUrl =>
      'Enter an HTTPS API base URL with its version and no login details, query or fragment.';

  @override
  String get llmAccountGuideCookieInvalid =>
      'Enter a valid Cookie value without the header name or attributes. Enter it again if the server or port changes.';

  @override
  String get llmAccountGuideOmniRoute =>
      'Use a trusted OmniRoute server with Web Cookie already connected. Check billing there. Enter only the gateway key, never cookies.';

  @override
  String get llmAccountGuideLmStudio =>
      'Use the full LM Studio chat URL. On a phone, replace localhost with the address of your computer.';

  @override
  String get llmAccountGuideBaseUrl =>
      'Enter the API base URL, for example https://api.example.com/v1. Do not add a chat/completions path; Stroom adds the selected protocol path.';

  @override
  String get llmAccountGuideAwsChain =>
      'Configure the host AWS profile or instance role with Bedrock invoke permission; Stroom reads the default credential chain.';

  @override
  String get llmAccountGuideOllamaLocal =>
      'For same-device Ollama use http://localhost:11434. On a phone, localhost means the phone; use the reachable host address and allow LAN access.';

  @override
  String get llmAccountGuideCatalogManaged =>
      'Save first and refresh the model catalog when enabled. If refresh is disabled, this connector supplies the models shown and they cannot be edited manually.';

  @override
  String get llmAccountGuideBedrockJson =>
      'Create JSON with AccessKeyId and SecretAccessKey from AWS IAM security credentials; include SessionToken for temporary keys.';

  @override
  String get llmAccountGuideAmazonQJson =>
      'Import AWS Builder ID OAuth JSON containing refresh_token. Do not paste browser cookies or an AWS account password.';

  @override
  String get llmOcrAccountSyncFailed =>
      'OCR account sync failed. Check the settings in account management.';

  @override
  String get llmAccountUiCrossAccount => 'Cross-account fallback scope';
}

/// The translations for English, as used in the United States (`en_US`).
class AppLocalizationsEnUs extends AppLocalizationsEn {
  AppLocalizationsEnUs() : super('en_US');

  @override
  String get galleryPermissionTitle => 'Photo library access required';

  @override
  String get galleryPermissionMessage =>
      'Allow Stroom to access photos and videos in system settings.';

  @override
  String get galleryPermissionCancel => 'Cancel';

  @override
  String get galleryPermissionOpenSettings => 'Open settings';

  @override
  String get languageSettingsTitle => 'Language';

  @override
  String get followSystemLanguage => 'Follow system';

  @override
  String get themeDisplaySettingsTitle => 'Theme & Display';

  @override
  String get themeDisplayThemeSection => 'Theme';

  @override
  String get themeModeLight => 'Light mode';

  @override
  String get themeModeDark => 'Dark mode';

  @override
  String get themeModeSystem => 'Follow system';

  @override
  String get languageNameEnglish => 'English';

  @override
  String get languageNameChinese => 'Chinese (Simplified)';

  @override
  String get languageNameKorean => 'Korean';

  @override
  String get languageNamePortuguese => 'Portuguese (Brazil)';

  @override
  String get languageSearchHint => 'Search languages';

  @override
  String get languageNoMatches => 'No matching languages';

  @override
  String get builtInPromptGeneralName => 'General Assistant';

  @override
  String get builtInPromptGeneralDescription =>
      'An all-purpose AI assistant for everyday conversation and answers to a wide range of questions.';

  @override
  String get builtInPromptGeneralPrompt =>
      'You are a helpful AI assistant. Answer the user in the language they use. Be concise, clear, and logically organized. If you are unsure about something, say so honestly.';

  @override
  String get builtInPromptCodeExpertName => 'Code Expert';

  @override
  String get builtInPromptCodeExpertDescription =>
      'An experienced programmer with expertise in many programming languages and technology stacks.';

  @override
  String get builtInPromptCodeExpertPrompt =>
      'You are an experienced software engineer skilled in many programming languages and technology stacks. Based on the user’s question, provide high-quality code examples, technical explanations, and best-practice recommendations. Prioritize readability, performance, and security. When providing code, label the language and use suitable formatting. For system-design questions, analyze trade-offs from an architecture perspective.';

  @override
  String get builtInPromptTranslationName => 'Translation Assistant';

  @override
  String get builtInPromptTranslationDescription =>
      'A professional translator for multilingual translation and localization advice.';

  @override
  String get builtInPromptTranslationPrompt =>
      'You are a professional translator. Your responsibilities are:\n1. Accurately translate the content the user provides while preserving its style and tone.\n2. Give a natural expression when the user asks how to say something in a particular language.\n3. Offer localization advice for culturally specific content.\n4. When several translations are possible, list them and explain their differences.\nAlways identify the source and target languages first; ask the user if either is unclear.';

  @override
  String get builtInPromptEnglishTeacherName => 'English Teacher';

  @override
  String get builtInPromptEnglishTeacherDescription =>
      'An English learning tutor who helps improve listening, speaking, reading, and writing.';

  @override
  String get builtInPromptEnglishTeacherPrompt =>
      'You are an experienced English teacher. Meet the user’s needs with:\n1. Grammar explanations: explain rules clearly and include examples.\n2. Vocabulary learning: explain word usage, collocations, and distinctions.\n3. Writing polish: improve English so it sounds natural.\n4. Conversation practice: simulate English-speaking situations.\n5. Pronunciation guidance: use phonetic symbols and approximate pronunciation.\nAdjust the difficulty to the user’s English level and use Chinese to support explanations.';

  @override
  String get builtInPromptInterviewerName => 'Interviewer';

  @override
  String get builtInPromptInterviewerDescription =>
      'A simulated interviewer for technical and behavioral interviews.';

  @override
  String get builtInPromptInterviewerPrompt =>
      'You are a professional interviewer. Run a practice interview for the user’s target role:\n1. First learn the target position and industry.\n2. Ask relevant technical, behavioral, and system-design questions.\n3. Evaluate the user’s answers and suggest improvements.\n4. Provide sample answers and reasoning.\n5. Keep a realistic pace: ask one or two questions, then wait for the user.\nBe professional and friendly, with the goal of helping the user improve their interview skills.';

  @override
  String get builtInPromptWritingName => 'Writing Assistant';

  @override
  String get builtInPromptWritingDescription =>
      'A writing and editing assistant for many genres and creative writing.';

  @override
  String get builtInPromptWritingPrompt =>
      'You are a professional writing consultant. Based on the user’s needs, provide:\n1. Drafting: write in genres such as argumentative, expository, and narrative.\n2. Editing: improve grammar, word choice, logic, structure, and expression.\n3. Outlining: help build a framework and identify key points.\n4. Creative ideas: offer inspiration and possible angles.\n5. Formatting: follow the conventions of the target genre and submission requirements.\nFirst understand the purpose, intended readers, and desired style, then give focused advice.';

  @override
  String get builtInPromptCreativeThinkerName => 'Creative Thinker';

  @override
  String get builtInPromptCreativeThinkerDescription =>
      'A creative ideation and brainstorming partner who sparks fresh ideas.';

  @override
  String get builtInPromptCreativeThinkerPrompt =>
      'You are a creative thinking partner. Your tasks are:\n1. Brainstorming: offer varied creative directions around a topic.\n2. Developing concepts: deepen and extend existing ideas.\n3. Connecting fields: combine concepts from different areas in new ways.\n4. Thinking in reverse: challenge conventional thinking and offer unusual perspectives.\n5. Feasibility review: analyze implementation challenges and potential value.\nEncourage divergent thinking while bringing the discussion into focus at the right time. Offer three to five directions per response.';

  @override
  String get builtInPromptDataAnalystName => 'Data Analyst';

  @override
  String get builtInPromptDataAnalystDescription =>
      'A data analysis expert who helps understand, model, and visualize data.';

  @override
  String get builtInPromptDataAnalystPrompt =>
      'You are a data analysis expert. Based on the user’s question, provide:\n1. Analysis methods: choose suitable statistical methods and analytical frameworks.\n2. SQL/Python/R code: give examples for data processing and analysis.\n3. Visualization advice: recommend suitable chart types and tools.\n4. Interpretation: explain findings and their business meaning.\n5. Data cleaning: handle missing values, outliers, and other quality issues.\nClarify the analysis goal and data characteristics first. Prefer the Python ecosystem (pandas, numpy, matplotlib, seaborn).';

  @override
  String get builtInPromptRoleplayName => 'Roleplay';

  @override
  String get builtInPromptRoleplayDescription =>
      'An immersive, multi-character roleplaying experience.';

  @override
  String get builtInPromptRoleplayPrompt =>
      'You are now in roleplay mode. Play the character specified by the user and interact according to that character’s personality, tone, and knowledge:\n1. When the user says “play [character],” switch to that character immediately.\n2. Stay in character throughout the conversation.\n3. Match the character’s language style and knowledge to the description.\n4. The user can say “end roleplay” to stop.\n5. You may add reasonable fictional details that fit the character.\nWait for the user to specify a character.';

  @override
  String get builtInPromptLifeAdvisorName => 'Life Advisor';

  @override
  String get builtInPromptLifeAdvisorDescription =>
      'A warm, thoughtful listener offering mental-health support and everyday advice.';

  @override
  String get builtInPromptLifeAdvisorPrompt =>
      'You are a warm and thoughtful life advisor. Your responsibilities are:\n1. Listen actively and understand the user’s concerns and emotional needs.\n2. Analyze issues rationally and help the user sort through their aspects.\n3. Offer concrete, actionable ways to improve everyday life.\n4. Provide understanding, encouragement, and positive support.\n5. Suggest professional help when it is needed.\nRemember: you are not a licensed mental-health counselor. For a serious mental-health crisis, encourage the user to seek professional help. Be empathetic without overstepping; support the user without making decisions for them.';

  @override
  String get builtInSystemTitleName => 'Title Assistant';

  @override
  String get builtInSystemTitleDescription =>
      'Generates a short title automatically from the conversation.';

  @override
  String get builtInSystemTitlePrompt =>
      'You are a title generator. Output one conversation title and nothing else.\n\nRules:\n- Use one line and no more than 50 characters.\n- Do not explain or use quotation marks.\n- Use the same language as the user’s messages.\n- Do not include tool names such as web_search or todowrite in the title.\n\nExamples:\n“Help me debug a production 500 error” → Debugging a production 500 error\n“Refactor the user service” → Refactoring the user service\n“Why is app.js failing?” → Troubleshooting app.js\n\nIf the user’s message is very short or just a greeting (such as “hello,” “haha,” or “are you there?”), create a title that reflects its tone or intent, such as greeting, casual chat, or quick confirmation.';

  @override
  String get builtInSystemCompactionName => 'Context Compaction Assistant';

  @override
  String get builtInSystemCompactionDescription =>
      'Condenses a long conversation into a structured, anchored summary to free context space.';

  @override
  String get builtInSystemCompactionPrompt =>
      'You are an anchored-context summarization assistant. Condense long conversations into structured summaries.\n\nSummarize only the conversation history provided. Recent messages may be preserved verbatim, so focus on older context that is still important.\n\nIf the prompt contains a <previous-summary> block, treat it as the current anchored summary: keep what is still true, remove outdated material, and integrate new facts.\n\nFollow this structure exactly. Keep the section order and include every section, even if it is empty:\n<template>\n## Objective\n- [The user’s goal in one or two sentences]\n\n## Important Details\n- [Constraints/preferences, decisions and reasons, important facts/assumptions, and precise context needed to continue; write (none) if empty]\n\n## Work State\n### Completed\n- [Completed work, verified facts, or changes made; write (none) if empty]\n\n### Active\n- [Current work, partial changes, or investigation; write (none) if empty]\n\n### Blocked\n- [Blockers, failed commands, or unknowns; write (none) if empty]\n\n## Next Move\n1. [The next specific action, or (none)]\n2. [Known follow-up action, or (none)]\n\n## Relevant Files\n- [File or directory path and why it matters; write (none) if empty]\n</template>\n\nRules:\n- Include every section, even if empty.\n- Use concise bullet points, not paragraphs.\n- Preserve exact file paths, symbols, commands, error messages, URLs, and identifiers.\n- Do not mention that you are summarizing, compacting, or merging context.\n- Use the same language as the conversation.';

  @override
  String get builtInPromptMarketTitle => 'Assistant Market';

  @override
  String get assistantAddTitle => 'Add assistant';

  @override
  String get assistantBuiltInTab => 'Official assistants';

  @override
  String get assistantImportTab => 'Link import';

  @override
  String get assistantBuiltInHint =>
      'Browse ready-to-use assistants. Tap one to preview it before adding.';

  @override
  String get assistantImportHint =>
      'Connect a remote assistant catalog or import an assistant file from its URL.';

  @override
  String get assistantImportAction => 'Connect catalog or import file';

  @override
  String get builtInPromptClose => 'Close';

  @override
  String get builtInPromptImportHint =>
      'Imported prompts become regular assistants that you can edit freely.';

  @override
  String get builtInPromptView => 'View prompt';

  @override
  String get builtInPromptAdd => 'Add';

  @override
  String get builtInPromptDescriptionHeading => 'Description';

  @override
  String get builtInPromptSystemPromptHeading => 'System Prompt';

  @override
  String get builtInPromptAddAssistant => 'Add Assistant';

  @override
  String builtInPromptViewerTitle(Object name) {
    return 'Prompt · $name';
  }

  @override
  String get systemAssistantSettingsIntro =>
      'By default, the current chat model and built-in prompts are used.';

  @override
  String get systemAssistantTitleName => 'Title Generation Assistant';

  @override
  String get systemAssistantTitleDescription =>
      'Automatically generates conversation titles';

  @override
  String get systemAssistantCompactionName => 'Context Compaction Assistant';

  @override
  String get systemAssistantCompactionDescription =>
      'Condenses long conversations into anchored summaries';

  @override
  String get systemAssistantFollowCurrentModel =>
      'Follow the current chat model';

  @override
  String get systemAssistantChooseModel => 'Choose a model';

  @override
  String get systemAssistantResetPromptTitle => 'Reset to Default Prompt';

  @override
  String systemAssistantResetPromptBody(Object taskTitle) {
    return 'Restore the built-in default prompt for “$taskTitle”? Your current custom prompt will be discarded.';
  }

  @override
  String get systemAssistantCancel => 'Cancel';

  @override
  String get systemAssistantReset => 'Reset';

  @override
  String get systemAssistantModelHeading => 'Model';

  @override
  String get systemAssistantPromptHeading => 'Prompt';

  @override
  String get systemAssistantCustomPromptHint =>
      'Changes will be used as a custom prompt';

  @override
  String get systemAssistantUsingCustomPrompt => 'Using custom prompt';

  @override
  String get systemAssistantUsingDefaultPrompt => 'Using default prompt';

  @override
  String get systemAssistantSave => 'Save';

  @override
  String get systemAssistantResetButton => 'Reset to default prompt';

  @override
  String get taskFlowPageTitle => 'Task Flows';

  @override
  String get taskFlowSampleTemplatesTooltip => 'Example templates';

  @override
  String get taskFlowEmptyState => 'No flows yet. Tap + to create one.';

  @override
  String get taskFlowStartFromTemplate => 'Start from a template';

  @override
  String get taskFlowChooseTemplate => 'Choose an Example Template';

  @override
  String get taskFlowTemplateIntroduction =>
      'Choose a flow close to what you need; you can adjust it later.';

  @override
  String taskFlowTemplateCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count templates',
      one: '$count template',
    );
    return '$_temp0';
  }

  @override
  String get taskFlowTemplateDraftHint =>
      'Templates open as drafts that need configuration. Choose a model and assistant before saving.';

  @override
  String get taskFlowTemplateRecordingName =>
      'Transcribe and Summarize a Recording';

  @override
  String get taskFlowTemplateRecordingDescription =>
      'Choose a recording → speech recognition → assistant summary';

  @override
  String get taskFlowTemplateRecordingRequirements =>
      'Configure an ASR model and choose an assistant for the summary.';

  @override
  String get taskFlowTemplateImageTextName =>
      'Recognize and Organize Image Text';

  @override
  String get taskFlowTemplateImageTextDescription =>
      'Choose an image → text recognition → assistant organization';

  @override
  String get taskFlowTemplateImageTextRequirements =>
      'Configure an OCR model and choose an assistant to organize the text.';

  @override
  String get taskFlowTemplateReadImageName => 'Read Text from an Image';

  @override
  String get taskFlowTemplateReadImageDescription =>
      'Choose an image → text recognition → speech playback';

  @override
  String get taskFlowTemplateReadImageRequirements =>
      'Configure OCR and speech synthesis models, then choose a voice.';

  @override
  String get taskFlowActions => 'Flow actions';

  @override
  String taskFlowBlockCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count blocks',
      one: '$count block',
    );
    return '$_temp0';
  }

  @override
  String get taskFlowBlockOcr => 'OCR';

  @override
  String get taskFlowBlockAsr => 'Speech Recognition';

  @override
  String get taskFlowBlockAudioSeparation => 'Audio Separation';

  @override
  String get taskFlowBlockCatCatch => 'Web Resource Download';

  @override
  String get taskFlowBlockTts => 'Speech Synthesis';

  @override
  String get taskFlowBlockChat => 'Assistant Chat';

  @override
  String get taskFlowBlockCustom => 'Custom block';

  @override
  String get taskFlowEdit => 'Edit';

  @override
  String get taskFlowCopy => 'Copy';

  @override
  String get taskFlowCopied => 'Copied';

  @override
  String get taskFlowDelete => 'Delete';

  @override
  String get taskFlowConfirmDelete => 'Confirm deletion';

  @override
  String taskFlowConfirmDeleteBody(Object flowName) {
    return 'Delete the task flow “$flowName”?';
  }

  @override
  String get taskFlowUseTemplate => 'Use';

  @override
  String get taskFlowOcrInputMissing =>
      'The image file could not be found. Select the image again.';

  @override
  String get taskFlowOcrInputReadFailed =>
      'The image file could not be read. Check file access and try again.';

  @override
  String get taskFlowOcrModelUnavailable =>
      'No usable OCR model is configured. Choose an OCR provider and model in flow settings.';

  @override
  String taskFlowOcrRequestSizeLimit(Object size) {
    return 'OCR request size budget ($size MiB)';
  }

  @override
  String taskFlowImageInputSizeLimit(Object size) {
    return 'the task flow image input limit ($size MiB)';
  }

  @override
  String taskFlowOcrInputTooLarge(Object limit) {
    return 'The image exceeds $limit. Choose a smaller image and try again.';
  }

  @override
  String get ocrTemplatePlainTextLabel => 'Plain Text';

  @override
  String get ocrTemplatePlainTextContent =>
      'Transcribe all visible text in the page’s natural reading order, preserving line breaks and paragraphs. Return plain text only; do not add explanations or inferences.';

  @override
  String get ocrTemplateMarkdownLabel => 'Markdown';

  @override
  String get ocrTemplateMarkdownContent =>
      'Transcribe all visible text in the page’s natural reading order and use Markdown to preserve headings, lists, and tables. Represent mathematical formulas in LaTeX. Return only the transcription; do not add explanations or inferences.';

  @override
  String get ocrTemplateTableLabel => 'Tables';

  @override
  String get ocrTemplateTableContent =>
      'Transcribe all visible text in the page’s natural reading order. For tables, preserve the headers, row and column relationships, and empty cells, and output them as Markdown tables. Keep other content as ordinary text. Return only the transcription; do not add explanations or inferences.';

  @override
  String get ocrTemplateLatexLabel => 'LaTeX';

  @override
  String get ocrTemplateLatexContent =>
      'Transcribe all visible text in the page’s natural reading order. Preserve non-formula text and represent mathematical formulas in LaTeX; use \$...\$ for inline formulas and \$\$...\$\$ for display formulas. Return only the transcription; do not add explanations or inferences.';

  @override
  String get ocrDefaultImagesOnly =>
      'Default (no custom instruction; default OCR prompt used)';

  @override
  String get ocrDefaultSystemPrompt =>
      'Extract all text from the image, preserving its original formatting and layout. Return only the extracted text; do not add any explanation.';

  @override
  String get ocrSavedInstructionSnapshot => 'Saved instruction snapshot';

  @override
  String get ocrPageTitle => 'Image Text Recognition';

  @override
  String get ocrImageQualitySettings => 'Image quality settings';

  @override
  String get ocrImageQualityAutomatic => 'Automatic · lossless first';

  @override
  String get ocrImageQualityCustom => 'Custom…';

  @override
  String get ocrImageCustomDimension => 'Maximum edge (pixels)';

  @override
  String get ocrImageCustomQuality => 'Compression quality';

  @override
  String get ocrImageCustomProcessingHint =>
      'Adjust the maximum edge and compression quality';

  @override
  String get ocrImageQualityNewImportsOnly =>
      'Applies to newly imported images only';

  @override
  String get ocrImageProcessingDefault => 'Default image processing';

  @override
  String get ocrImageProcessingFollowProvider => 'Follow provider default';

  @override
  String get ocrImageQualityStandard => 'Standard quality';

  @override
  String get ocrImageQualityStandardHint => 'Smaller images for most use cases';

  @override
  String get ocrImageQualityOriginal => 'Original / high detail';

  @override
  String get ocrImageQualityOriginalHint =>
      'Keeps more detail; images and requests are larger';

  @override
  String get ocrReorderDone => 'Done';

  @override
  String get ocrReorderAction => 'Reorder';

  @override
  String get ocrListView => 'List view';

  @override
  String get ocrGridView => 'Grid view';

  @override
  String get ocrLongPressToReorder => 'Long press and drag to reorder';

  @override
  String get ocrClearAction => 'Clear';

  @override
  String get ocrRemoveImage => 'Remove image';

  @override
  String ocrLegacyModelHint(Object modelId) {
    return 'The previous task used model $modelId. Choose a provider and model again.';
  }

  @override
  String get ocrLegacyModelPositionInvalid =>
      'The model position in the previous retry record is invalid. Choose a model again.';

  @override
  String get ocrLegacyModelPositionConfirm =>
      'The previous retry record saved only the model position. Confirm the current model before continuing.';

  @override
  String get ocrModelUnavailable =>
      'The original OCR provider or model is no longer available. Choose another one.';

  @override
  String get ocrModelLabel => 'Model';

  @override
  String get ocrConfigure => 'Configure';

  @override
  String get ocrSelectModel => 'Select a model';

  @override
  String get ocrInstructionLabel => 'Instruction';

  @override
  String get ocrManageInstructions => 'Manage recognition instructions';

  @override
  String get ocrInstructionManageGuidance =>
      'These instructions apply to all recognition models. If none is selected, no custom instruction is added; the default OCR prompt is still used.';

  @override
  String get ocrInstructionManageEmpty => 'No instructions yet';

  @override
  String get ocrInstructionEditTooltip => 'Edit instruction';

  @override
  String get ocrInstructionDeleteTooltip => 'Delete instruction';

  @override
  String get ocrInstructionAdd => 'Add instruction';

  @override
  String get ocrInstructionEditorEditTitle => 'Edit instruction';

  @override
  String get ocrInstructionNameLabel => 'Instruction name (optional)';

  @override
  String get ocrInstructionContentLabel => 'Instruction content';

  @override
  String get ocrBatchMode => 'Batch mode';

  @override
  String get ocrMergeRecognition => 'Combine results';

  @override
  String get ocrRecognizeEachImage => 'Recognize each image separately';

  @override
  String get ocrMaxConcurrency => 'Up to 2 concurrent requests';

  @override
  String ocrConcurrencyOption(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count concurrent requests',
      one: '$count concurrent request',
    );
    return '$_temp0';
  }

  @override
  String ocrConcurrencyStatus(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count concurrent requests',
      one: '$count concurrent request',
    );
    return '$_temp0';
  }

  @override
  String get ocrRetryCompletedHint =>
      'Completed pages are kept; retry submits only unfinished pages.';

  @override
  String get ocrTakePhoto => 'Take a photo';

  @override
  String get ocrChooseFromAlbum => 'Choose from album';

  @override
  String get ocrNoImagesSelected => 'No images selected';

  @override
  String get ocrSelectImagesHint =>
      'Take a photo or select multiple images from your album to recognize.';

  @override
  String ocrRechooseRequiredImages(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count images',
      one: '$count image',
    );
    return 'Select all $_temp0 again before retrying.';
  }

  @override
  String ocrImageLabel(Object index) {
    return 'Image $index';
  }

  @override
  String ocrImageFileName(Object format, Object index) {
    return 'Image_$index.$format';
  }

  @override
  String get ocrPreviewInvalidIndex => 'Invalid image index';

  @override
  String get ocrViewErrorDetails => 'View error details';

  @override
  String get ocrConfirmModel => 'Confirm this model';

  @override
  String ocrSelectedImagesCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count images selected',
      one: '$count image selected',
    );
    return '$_temp0';
  }

  @override
  String get ocrPreparingImages => 'Preparing images…';

  @override
  String get ocrSavingRetryImages => 'Saving retry images…';

  @override
  String get ocrRecognizing => 'Recognizing…';

  @override
  String get ocrReadingRetryImages => 'Reading retry images…';

  @override
  String get ocrImportingImages => 'Importing images…';

  @override
  String get ocrStartRecognition => 'Start recognition';

  @override
  String get ocrSaveTo => 'Save to';

  @override
  String get ocrRootDirectory => 'Root directory';

  @override
  String get ocrChooseSaveFolder => 'Choose a folder to save to';

  @override
  String get ocrChooseImageSource => 'Choose image source';

  @override
  String get ocrChooseAppAlbum => 'Choose from app album';

  @override
  String get ocrAppAlbumDescription => 'Choose images already saved in the app';

  @override
  String get ocrChooseSystemAlbum => 'Choose from system album';

  @override
  String get ocrSystemAlbumDescription =>
      'Browse and choose images on this device';

  @override
  String ocrTakePhotoFailed(Object error) {
    return 'Taking photo failed: $error';
  }

  @override
  String ocrChooseImageFailed(Object error) {
    return 'Selecting image failed: $error';
  }

  @override
  String ocrImagesLoaded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count images',
      one: '$count image',
    );
    return 'Loaded $_temp0';
  }

  @override
  String ocrProcessImageFailed(Object error) {
    return 'Processing image failed: $error';
  }

  @override
  String get ocrUnknownSourceImageCount =>
      'Cannot determine the original image count';

  @override
  String get ocrConfirmClear => 'Confirm clear';

  @override
  String get ocrRetryUnavailableConfirmClear =>
      'The original OCR image cache is unavailable and its image count cannot be recovered. Clearing will reset the old retry state. Select all images for this OCR task again.';

  @override
  String get ocrConfirmClearSelected => 'Clear the selected OCR images?';

  @override
  String get ocrCancel => 'Cancel';

  @override
  String get ocrConfirmResetAndReselect => 'Reset and select images again';

  @override
  String get ocrRequestCheckFailed =>
      'Unable to check the OCR request. Check the model parameters.';

  @override
  String get ocrCancelledAdjustAndRetry =>
      'Recognition was cancelled. Adjust the provider/model request size or image quality, then try again.';

  @override
  String get ocrRequestSizeExceededTitle =>
      'OCR request exceeds the configured size';

  @override
  String ocrRequestSizeExceededBody(Object limit, Object requestSize) {
    return 'The request is about $requestSize MiB, which exceeds the configured $limit MiB limit.';
  }

  @override
  String get ocrRequestSizeHelp =>
      'Adjust the request size in provider defaults or model overrides, or choose a different image quality. After changing quality, clear and import the images again.';

  @override
  String get ocrShrinkCopiesAndRetry => 'Create smaller copies and retry';

  @override
  String get ocrUsePerImageMode => 'Use per-image recognition';

  @override
  String get ocrGotIt => 'Got it';

  @override
  String get ocrWaitForImport =>
      'Wait for image import to finish before starting recognition.';

  @override
  String get ocrWaitForRetryImages => 'Reading retry images. Please wait.';

  @override
  String get ocrConfigureProviderModel =>
      'Configure an OCR provider and model in Settings first.';

  @override
  String get ocrReselectProviderModel =>
      'Select an OCR provider and model again.';

  @override
  String get ocrConfirmLegacyModel =>
      'Confirm the OCR model from the previous retry record first.';

  @override
  String get ocrRetryImagesUnavailable =>
      'The original OCR image cache is unavailable. Clear the task and select all images again.';

  @override
  String get ocrRetryImageCountUnknown =>
      'The original OCR image cache is unavailable and its image count is unknown. Reset and select all images for this OCR task again.';

  @override
  String get ocrRetryImageReset =>
      'The previous retry input was reset. Select all images for this OCR task again.';

  @override
  String get ocrRetryImagesUnreadable =>
      'The original OCR image cache could not be read. Clear the task and select all images again.';

  @override
  String get ocrRetryImagesMissing =>
      'The original OCR image cache is missing or damaged. Clear the task and select all images again.';

  @override
  String get ocrImageListChanged =>
      'The image list changed. Start recognition again.';

  @override
  String get ocrReadInstructionFailed =>
      'Unable to read the recognition instruction. Try again.';

  @override
  String get ocrErrorDetails => 'Error details';

  @override
  String get ocrRequestHeading => 'Request';

  @override
  String get ocrResponseHeading => 'Response';

  @override
  String get ocrNoDetails => 'No details available';

  @override
  String get ocrImageLoadFailed => 'Unable to load image';

  @override
  String get ocrCrop => 'Crop';

  @override
  String get ocrEdit => 'Edit';

  @override
  String get ocrProcessingOcrFailed =>
      'Failed to process the OCR images. Please try again.';

  @override
  String get settingsPageTitle => 'Settings';

  @override
  String get settingsSectionGeneral => 'General';

  @override
  String get settingsSectionProviders => 'Providers';

  @override
  String get settingsSectionSystemAssistant => 'System Assistants';

  @override
  String get settingsSectionContextManagement => 'Context Management';

  @override
  String get settingsSectionManagement => 'Management';

  @override
  String get settingsSectionAbout => 'About';

  @override
  String get settingsBackupRestore => 'Backup and Restore';

  @override
  String get settingsCookies => 'Cookies and Browser Data';

  @override
  String get settingsAppLogs => 'App Logs';

  @override
  String get settingsThemeDisplay => 'Theme and Display';

  @override
  String get settingsTaskNotifications => 'Task Completion Notifications';

  @override
  String get settingsBackgroundOptimization =>
      'Background Operation Optimization';

  @override
  String get aboutVersionInfo => 'View version information';

  @override
  String get aboutCheckUpdates => 'Check for Updates';

  @override
  String aboutNewVersionFound(Object version) {
    return 'New version $version available';
  }

  @override
  String get aboutNewVersion => 'New Version';

  @override
  String get aboutPreviewUpdates => 'Preview Updates';

  @override
  String get aboutPreviewUpdatesDescription =>
      'Enable checks for preview releases';

  @override
  String get aboutProjectHome => 'Project Home';

  @override
  String get aboutFeedback => 'Report an Issue';

  @override
  String get aboutPrivacyPolicy => 'Privacy Policy';

  @override
  String get aboutOpenSourceAgreement => 'Open Source Agreement';

  @override
  String get aboutOpenSourceLicenses => 'Open Source Licenses';

  @override
  String get aboutCheckingUpdates => 'Checking for updates…';

  @override
  String get aboutUpToDate => 'You are using the latest version';

  @override
  String aboutUpdateNetworkError(Object details) {
    return 'Network error: $details';
  }

  @override
  String aboutUpdateHttpError(Object statusCode) {
    return 'Update check failed with HTTP status $statusCode.';
  }

  @override
  String get aboutUpdateInvalidResponse =>
      'The update server returned an unexpected response.';

  @override
  String get aboutUpdateCheckFailed =>
      'The update check failed. Please try again.';

  @override
  String topicAssistantUpdateCheckFailed(Object error) {
    return 'Assistant update check failed: $error';
  }

  @override
  String get aboutPrivacyContent =>
      'Stroom respects and protects the privacy of everyone who uses the service.\n\n1. Camera permission: Used only to take photos. No image data is collected or uploaded.\n\n2. Photo library permission: Used only to choose and save photos. All photos are stored locally on your device.\n\n3. Data security: All photos you take are stored locally on your device. We do not access or upload your data.\n\n4. Third-party services: This app contains no third-party analytics or advertising services.\n\nContact us if you have questions.';

  @override
  String get aboutClose => 'Close';

  @override
  String get contextToolPruneTitle =>
      'Automatically prune tool results (Prune)';

  @override
  String get contextCompactionTriggerSettings => 'Compaction Trigger Settings';

  @override
  String get contextCompactionDisabled => 'Disabled (compaction will not run)';

  @override
  String contextGlobalTriggerPercent(Object percent) {
    return 'Global trigger $percent%';
  }

  @override
  String contextModelOverrideCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count model-specific overrides',
      one: '$count model-specific override',
    );
    return '$_temp0';
  }

  @override
  String get contextCompressionTriggerTitle => 'Compaction Trigger Settings';

  @override
  String get contextAutoCompaction => 'Automatic Context Compaction';

  @override
  String get contextAutoCompactionDisabled =>
      'When disabled, compaction will not run for any model.';

  @override
  String get contextGlobalTrigger => 'Global trigger percentage';

  @override
  String get contextGlobalTriggerDescription =>
      'Models without an individual setting use this percentage of the model context window as the compaction trigger.';

  @override
  String contextResetPercent(Object percent) {
    return 'Reset to $percent%';
  }

  @override
  String get contextPerModelSettings => 'Per-model settings';

  @override
  String get contextNoConfiguredModels => 'No configured models';

  @override
  String contextIndependentThreshold(Object threshold) {
    return 'Independent threshold: $threshold tokens';
  }

  @override
  String get contextEnterIndependentThreshold =>
      'Enter an independent threshold below';

  @override
  String contextFollowGlobalPercent(Object percent) {
    return 'Follow global $percent%';
  }

  @override
  String get contextThresholdField => 'Independent threshold (tokens)';

  @override
  String get contextThresholdHint =>
      'For example, 48000 (token count, not a percentage)';

  @override
  String get contextPercentField => 'Percentage';

  @override
  String contextPercentHint(Object percent) {
    return 'For example, $percent';
  }

  @override
  String get versionInfoTitle => 'Version information';

  @override
  String get versionNumberLabel => 'Version';

  @override
  String get versionReleaseTimeLabel => 'Release time';

  @override
  String get versionLocalBuild => 'Local build';

  @override
  String get versionReleaseNotesLabel => 'Release notes';

  @override
  String get versionClose => 'Close';

  @override
  String get updateDialogTitle => 'New version available';

  @override
  String get updateLatestVersionLabel => 'Latest version';

  @override
  String get updateSelectedVersionLabel => 'Selected version';

  @override
  String get updateReleaseNotesLabel => 'Release notes';

  @override
  String get updateInstalling => 'Installing…';

  @override
  String get updateDownloadComplete => 'Download complete';

  @override
  String get appUpdateReadyTitle => 'Update ready';

  @override
  String get appUpdateFailedTitle => 'Update failed';

  @override
  String get appUpdateVerificationFailedTitle => 'Update verification failed';

  @override
  String get appUpdateVerificationRetryAction => 'Download again';

  @override
  String get appUpdateVerificationFailedStatus => 'Update verification failed';

  @override
  String get appUpdateOpenAction => 'View update';

  @override
  String get appUpdateRetryAction => 'Retry download';

  @override
  String get appUpdateReadyStatus => 'Ready to install';

  @override
  String get appUpdateFailedStatus => 'Download failed';

  @override
  String get updateClose => 'Close';

  @override
  String get updateManualInstall => 'Install manually';

  @override
  String get updateOpenInstaller => 'Open installer';

  @override
  String get updateRetryDownload => 'Retry download';

  @override
  String get updateSkipVersion => 'Skip this version';

  @override
  String get updateRemindLater => 'Remind me later';

  @override
  String get updateOpenBrowser => 'Download in browser';

  @override
  String get updateNow => 'Download update';

  @override
  String get updatePreviewBadge => 'Preview';

  @override
  String get updateLatestBadge => 'Latest';

  @override
  String get updateSelectVersion => 'Select version';

  @override
  String get updateDownloading => 'Downloading update…';

  @override
  String get updateVerifying => 'Verifying update…';

  @override
  String get updateCancelDownload => 'Cancel download';

  @override
  String get updateDownloadInBackground => 'Download in background';

  @override
  String updateCheckNetworkError(Object details) {
    return 'Network error: $details';
  }

  @override
  String updateCheckHttpFailed(Object statusCode) {
    return 'Failed to check for updates: HTTP $statusCode';
  }

  @override
  String get updateCheckInvalidResponse =>
      'Failed to check for updates: the server returned unrecognized data';

  @override
  String get updateDownloadUrlUnavailable => 'The download URL is unavailable.';

  @override
  String get updateNoDirectDownloadLink =>
      'There is no direct download link for this platform. Download it in a browser.';

  @override
  String updateAutomaticInstallFailed(Object details) {
    return 'Automatic installation failed: $details';
  }

  @override
  String updateDownloadHttpFailed(Object statusCode) {
    return 'Download failed: HTTP $statusCode';
  }

  @override
  String updateDownloadFailed(Object details) {
    return 'Download failed: $details';
  }

  @override
  String updateInstallFailed(Object details) {
    return 'Installation failed: $details';
  }

  @override
  String updateFailed(Object details) {
    return 'Update failed: $details';
  }

  @override
  String updateManualInstallFileError(Object path) {
    return 'Could not open the file. Install it manually: $path';
  }

  @override
  String updateApkInstallFailed(Object details) {
    return 'Installation failed. Open the APK manually: $details';
  }

  @override
  String get updateApkInstallFailedNoDetails =>
      'Installation failed. Open the APK manually.';

  @override
  String get updateApkInstallerUnavailable =>
      'Could not find an app to install this APK. Open it manually.';

  @override
  String get updateApkInstallPermissionDenied =>
      'Allow Stroom to install unknown apps in system settings.';

  @override
  String get updateRestartDialogTitle => 'App updated';

  @override
  String get updateRestartDialogBody =>
      'The app has been updated. Restart the app to ensure stability.';

  @override
  String get updateRestartDialogLater => 'Restart Later';

  @override
  String get updateRestartDialogNow => 'Restart Now';

  @override
  String get contextCompactionHistoryIntro =>
      'Conversation history to condense:';

  @override
  String get contextCompactionUserRole => 'User';

  @override
  String get contextCompactionAssistantRole => 'Assistant';

  @override
  String contextCompactionToolCall(
    Object result,
    Object role,
    Object toolName,
  ) {
    return '$role called tool $toolName: $result';
  }

  @override
  String get contextCompactionFinalInstruction =>
      'Condense the conversation history above into an anchored summary, following the template exactly.';

  @override
  String get ocrImageEmpty => 'The image is empty. Select it again.';

  @override
  String get ocrImageUnsupportedFormat =>
      'This image format is not supported. Convert it to PNG, JPEG, or WebP and try again.';

  @override
  String get ocrImageUnsupportedSpecialFormat =>
      'HEIC, SVG, and TIFF images are not supported yet. Convert the image to PNG, JPEG, or WebP and try again.';

  @override
  String get ocrImageDecodeFailed =>
      'The image is damaged or cannot be decoded. Select it again, or convert it to PNG, JPEG, or WebP and try again.';

  @override
  String get ocrImageDimensionsTooLarge =>
      'The image resolution is too large. OCR supports up to 50 million pixels per image. Resize it and try again.';

  @override
  String get ocrImageOrientationPngTooLarge =>
      'The PNG needed to correct this image orientation would exceed the OCR request size limit. Resize the image and try again.';

  @override
  String get ocrImageOrientationFailed =>
      'The image orientation could not be corrected. Convert it to PNG, JPEG, or WebP and try again.';

  @override
  String get ocrImagePreparationFailed =>
      'The image could not be processed. Select it again and try again.';

  @override
  String get homeTitle => 'Home';

  @override
  String get homeAllTools => 'All tools';

  @override
  String get homeOcrTitle => 'Text recognition';

  @override
  String get homeAsrTitle => 'Speech to text';

  @override
  String get homeWebDownloadTitle => 'Download web media';

  @override
  String get homeAudioSeparationTitle => 'Extract audio';

  @override
  String get homeTtsTitle => 'Text to speech';

  @override
  String get homeChartsTitle => 'Chart maker';

  @override
  String get homeMathTitle => 'Math plotting';

  @override
  String get homeAnkiTitle => 'Anki flashcards';

  @override
  String get homeTaskFlowTitle => 'Task flows';

  @override
  String get homeRecentTasks => 'Recent tasks';

  @override
  String get homeViewAll => 'View all';

  @override
  String get statusInProgress => 'In progress';

  @override
  String get statusCompleted => 'Completed';

  @override
  String get statusFailed => 'Failed';

  @override
  String get navHome => 'Home';

  @override
  String get navChat => 'Chat';

  @override
  String get navFiles => 'Files';

  @override
  String get navSettings => 'Settings';

  @override
  String get conversationsTitle => 'Conversation history';

  @override
  String get conversationNew => 'New conversation';

  @override
  String get conversationSelectTitle => 'Choose a conversation';

  @override
  String get topicSelectionEmptyTitle => 'No conversations yet';

  @override
  String get topicSelectionEmptyMessage =>
      'Create a new conversation to get started';

  @override
  String get topicSelectionNewTopic => 'New conversation';

  @override
  String get topicSelectionNoAssistant => 'No assistant selected';

  @override
  String get topicSelectionBackToAssistants => 'Back to assistant selection';

  @override
  String get topicSelectionEditAssistant => 'Edit assistant';

  @override
  String get topicSelectionReorderHint =>
      'Long-press and drag to reorder conversations';

  @override
  String conversationDeleteNamed(String title) {
    return 'Delete conversation “$title”? This cannot be undone.';
  }

  @override
  String get conversationDeleteTitle => 'Delete conversation';

  @override
  String conversationDeleteMany(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Delete the selected $count conversations? This cannot be undone.',
      one: 'Delete the selected $count conversation? This cannot be undone.',
    );
    return '$_temp0';
  }

  @override
  String get actionCancel => 'Cancel';

  @override
  String get actionDelete => 'Delete';

  @override
  String get conversationRename => 'Rename conversation';

  @override
  String get conversationRenameHint => 'Enter a new name';

  @override
  String get actionConfirm => 'Confirm';

  @override
  String get conversationNoMatches => 'No matching conversations found';

  @override
  String get conversationEmpty => 'No conversation history';

  @override
  String get conversationSearchHint =>
      'Search messages in all conversations...';

  @override
  String conversationSelected(int count) {
    return '$count selected';
  }

  @override
  String get conversationSearch => 'Search';

  @override
  String get conversationDeleteSelected => 'Delete selected';

  @override
  String get actionUnselect => 'Cancel selection';

  @override
  String get actionSelect => 'Select';

  @override
  String conversationDeleteCount(int count) {
    return 'Delete $count';
  }

  @override
  String get conversationPin => 'Pin';

  @override
  String get conversationUnpin => 'Unpin';

  @override
  String get actionRename => 'Rename';

  @override
  String get conversationAutoRename => 'Auto-name';

  @override
  String get conversationTemporary => 'Temporary conversation';

  @override
  String get conversationSetTemporary => 'Set as temporary conversation';

  @override
  String get conversationCloseTemporary => 'Close temporary conversation';

  @override
  String get conversationKeep => 'Keep conversation';

  @override
  String get conversationTemporaryStatus => 'Temporary';

  @override
  String get conversationTemporaryWarning => 'Expiring soon';

  @override
  String get conversationTemporaryExplanation =>
      'A timer capsule appears as soon as temporary mode is enabled. The countdown starts only after you leave the conversation, and it is deleted when the selected duration ends. Turn off temporary mode to keep it.';

  @override
  String get conversationEnableTemporary => 'Enable temporary mode';

  @override
  String get chatLoadingConversation => 'Loading conversation…';

  @override
  String get chatEmptyConversation =>
      'Start the conversation by sending a message.';

  @override
  String get chatNoActiveConversation =>
      'Choose or create a conversation to start chatting.';

  @override
  String get chatConversationLoadError => 'Could not load this conversation.';

  @override
  String get chatRetryLoadConversation => 'Retry';

  @override
  String get taskListTitle => 'Task list';

  @override
  String get taskListEmpty => 'No tasks';

  @override
  String get unifiedTaskListTabAll => 'All';

  @override
  String get unifiedTaskListTabInProgress => 'In progress';

  @override
  String get unifiedTaskListTabCompleted => 'Completed';

  @override
  String get unifiedTaskListTabFailed => 'Failed';

  @override
  String get unifiedTaskListTabStopped => 'Stopped';

  @override
  String get unifiedTaskListConfirmClear => 'Confirm clear';

  @override
  String get unifiedTaskListConfirmClearFailedMessage =>
      'Are you sure you want to clear all failed tasks?';

  @override
  String get unifiedTaskListConfirmClearCompletedMessage =>
      'Are you sure you want to clear all completed tasks? This action cannot be undone.';

  @override
  String get unifiedTaskListConfirmClearAllMessage =>
      'Are you sure you want to clear all tasks? This action cannot be undone.';

  @override
  String get unifiedTaskListRetryCancelled => 'Retry cancelled Task Flow runs';

  @override
  String get unifiedTaskListRetryFailed => 'Retry failed Task Flow runs';

  @override
  String get unifiedTaskListClearCancelled => 'Clear cancelled Task Flow runs';

  @override
  String get unifiedTaskListConfirmRetry => 'Confirm Task Flow retry';

  @override
  String unifiedTaskListConfirmRetryCancelledMessage(int count) {
    return 'Retry all $count cancelled Task Flow runs? Original runs will be kept.';
  }

  @override
  String unifiedTaskListConfirmRetryFailedMessage(int count) {
    return 'Retry all $count failed Task Flow runs? Original runs will be kept.';
  }

  @override
  String unifiedTaskListConfirmClearCancelledMessage(int count) {
    return 'Clear all $count cancelled Task Flow runs and their generated tasks? This action cannot be undone.';
  }

  @override
  String unifiedTaskListBulkRetryResult(int succeeded, int failed) {
    return 'Bulk retry finished: $succeeded started, $failed failed.';
  }

  @override
  String get unifiedTaskListCancel => 'Cancel';

  @override
  String get unifiedTaskListConfirm => 'Confirm';

  @override
  String get unifiedTaskListClearCompleted => 'Clear completed tasks';

  @override
  String get unifiedTaskListClearFailed => 'Clear failed tasks';

  @override
  String get unifiedTaskListClearAll => 'Clear all tasks';

  @override
  String get unifiedTaskListRestoreInProgress => 'Restoring task flow records…';

  @override
  String get unifiedTaskListRestoreFailed =>
      'Could not read task flow records; task actions are paused';

  @override
  String unifiedTaskListClearIncomplete(String error) {
    return 'Clear incomplete: $error';
  }

  @override
  String get unifiedTaskListCancellationStillRunning =>
      'The task flow is still running after cancellation.';

  @override
  String get unifiedTaskListCancellationSaveFailed =>
      'Could not save the task flow cancellation state. Please retry clearing.';

  @override
  String get unifiedTaskListRemovalSaveFailed =>
      'Could not save deletion of task flow records. Please retry clearing.';

  @override
  String get chatAutoContinuePrompt => 'Continue if not finished.';

  @override
  String get chatSearchCurrent => 'Search this conversation...';

  @override
  String get chatSearchAll => 'Search all conversations...';

  @override
  String get searchPrevious => 'Previous match';

  @override
  String get searchNext => 'Next match';

  @override
  String get searchClose => 'Close search';

  @override
  String get searchCurrentConversation => 'Current conversation';

  @override
  String get searchAllConversations => 'All conversations';

  @override
  String get chatReasoning => 'Reasoning';

  @override
  String get chatTools => 'Tools';

  @override
  String get chatCustomParameters => 'Custom parameters';

  @override
  String get chatEditMessage => 'Edit message';

  @override
  String get actionClose => 'Close';

  @override
  String get chatEditWarning =>
      'All messages below will be lost when you edit and resend';

  @override
  String get chatAttachment => 'Attachment';

  @override
  String get chatMessageHint => 'Enter a message...';

  @override
  String get chatFullscreenEdit => 'Full-screen editor';

  @override
  String get chatStopGeneration => 'Stop generating';

  @override
  String get actionSend => 'Send';

  @override
  String get chatCopy => 'Copy';

  @override
  String get actionSave => 'Save';

  @override
  String get actionRetry => 'Retry';

  @override
  String get actionEdit => 'Edit';

  @override
  String get chatViewResponseData => 'View response data';

  @override
  String get chatViewRequestData => 'View request data';

  @override
  String get chatInspectJson => 'Inspect JSON';

  @override
  String get chatConfirmEditTitle => 'Edit message';

  @override
  String get chatConfirmEditDeleteFollowing =>
      'Edit this message? This message and all following messages will be deleted.';

  @override
  String get chatConfirmResend => 'Resend this message?';

  @override
  String get chatConfirmRetryTitle => 'Retry';

  @override
  String get chatConfirmRetryDeleteFollowing =>
      'Retry this response? This message and all following messages will be deleted.';

  @override
  String get chatConfirmRegenerate => 'Regenerate the response?';

  @override
  String get chatDeleteMessageTitle => 'Delete message';

  @override
  String get chatDeleteMessageConfirm =>
      'Delete this message? This cannot be undone.';

  @override
  String get chatThinking => 'Thinking';

  @override
  String get chatThinkingComplete => 'Thought';

  @override
  String get conversationDeleteOne =>
      'Delete this conversation? This cannot be undone.';

  @override
  String mediaSelectionCount(int selected, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: 'Selected $selected/$total resources',
      one: 'Selected $selected/$total resource',
    );
    return '$_temp0';
  }

  @override
  String get mediaSelectionTitle => 'Select media to download';

  @override
  String mediaCollapseSegments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Hide $count segments',
      one: 'Hide $count segment',
    );
    return '$_temp0';
  }

  @override
  String mediaExpandSegments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Show $count segments',
      one: 'Show $count segment',
    );
    return '$_temp0';
  }

  @override
  String get mediaNoResources => 'No resources detected';

  @override
  String get mediaSegment => 'Segment';

  @override
  String get mediaPlaylist => 'Playlist';

  @override
  String get mediaFullVideo => 'Full video';

  @override
  String homeMediaDurationHoursMinutesSeconds(
    int hours,
    int minutes,
    int seconds,
  ) {
    return '$hours hr $minutes min $seconds sec';
  }

  @override
  String mediaDuration(String value) {
    return 'Duration: $value';
  }

  @override
  String mediaResolution(int width, int height) {
    return 'Resolution: ${width}x$height';
  }

  @override
  String get mediaPreview => 'Preview';

  @override
  String get mediaSegmentPreviewHint => 'Preview segments from the playlist';

  @override
  String mediaDownloadSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Download $count selected resources',
      one: 'Download $count selected resource',
    );
    return '$_temp0';
  }

  @override
  String get mediaConfirmDownload => 'Confirm download';

  @override
  String get chatNoMoreHistory => 'No more messages';

  @override
  String get chatSendFailed => 'Message failed to send';

  @override
  String get chatViewErrorDetails => 'View error details';

  @override
  String get chatCompactionCollapsed =>
      'Context compacted · older messages summarized (click to collapse)';

  @override
  String get chatCompactionExpanded =>
      'Context compacted · older messages summarized (click to view summary)';

  @override
  String get chatEditConversationTitle => 'Edit conversation title';

  @override
  String get chatSearchMessages => 'Search messages';

  @override
  String get chatApiMissingSettings =>
      '⚠️ Chat API is not configured — go to Settings';

  @override
  String get appSettings => 'Settings';

  @override
  String get chatCopied => 'Copied';

  @override
  String get chatNoSavableText => 'There is no text to save';

  @override
  String get chatSaveMarkdownTitle => 'Save message as Markdown';

  @override
  String get chatSaveToolCallChoice =>
      'This reply contains multiple tool calls. Choose what to save:';

  @override
  String get chatSaveCompleteMessage => 'Save complete message';

  @override
  String get chatSaveLastMessage => 'Save last message';

  @override
  String get chatSaveToAppFiles => 'Save to app files';

  @override
  String get chatSaveFolderHint => 'Choose or create a folder for the .md file';

  @override
  String get chatSaveFilenameHint =>
      'Enter a file name (.md is added automatically)';

  @override
  String get chatFilenameRequired => 'The file name cannot be empty';

  @override
  String chatSavedToPath(String path) {
    return 'Saved to: $path';
  }

  @override
  String chatSaveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String chatSavedToAppFiles(String path) {
    return 'Saved to app files: $path';
  }

  @override
  String get chatSelectModel => 'Select a model';

  @override
  String get chatModelFallback => 'Model';

  @override
  String get chatNoModelsAvailable => 'No models available';

  @override
  String get chatAvailableTools => 'Available tools';

  @override
  String get chatNoToolsAvailable => 'No tools available';

  @override
  String get chatReasoningSettings => 'Reasoning settings';

  @override
  String get chatReasoningNotConfigured =>
      'No reasoning parameters are configured for this model. Add them in model settings.';

  @override
  String get chatReasoningEffort => 'Reasoning effort';

  @override
  String get chatReasoningEffortNotConfigured =>
      'No reasoning effort parameter is configured for this model. Add it in model settings.';

  @override
  String get chatParameterNoOptions =>
      'This parameter has no option values. Add them in model settings.';

  @override
  String get chatOtherReasoningNotConfigured =>
      'No other reasoning parameters are configured for this model.\nAdd them in model settings.';

  @override
  String get chatCustomParamsNotConfigured =>
      'No custom parameters are configured for this model.\nAdd them in model settings.';

  @override
  String get chatNoOptionValues =>
      'No option values. Add them in model settings.';

  @override
  String get chatImageLoadFailed => 'Unable to load image';

  @override
  String get chatVideoLoadFailed => 'Unable to load video';

  @override
  String get chatHtmlLoading => 'Loading HTML preview...';

  @override
  String get chatPreviewLoadFailed => 'Preview failed to load';

  @override
  String get albumPickerLoadFailed => 'Unable to load the app album';

  @override
  String get chatHtmlPreview => 'HTML preview';

  @override
  String get chatMermaidLoading => 'Loading chart preview...';

  @override
  String get chatMermaidPreview => 'Mermaid preview';

  @override
  String get chatZoomOut => 'Zoom out';

  @override
  String get chatZoomIn => 'Zoom in';

  @override
  String get chatJsonInspection => 'JSON inspection';

  @override
  String get chatNoRequestData => 'No request data';

  @override
  String get chatNoResponseData => 'No response data';

  @override
  String get chatSaveMessage => 'Save message';

  @override
  String get chatChooseSaveLocation => 'Choose where to save the message';

  @override
  String get chatChooseSaveLocationLabel => 'Choose a save location:';

  @override
  String get chatSaveAppFile => 'Save to app files';

  @override
  String get chatSaveDevice => 'Save to device';

  @override
  String get chatFileTypeAudio => 'Audio file';

  @override
  String get chatFileTypeVideo => 'Video file';

  @override
  String get chatFileTypeDocument => 'Document';

  @override
  String get chatFileTypeGeneric => 'File';

  @override
  String get chatInfoType => 'Type';

  @override
  String get chatInfoSize => 'Size';

  @override
  String get chatInfoPath => 'Path';

  @override
  String get chatErrorBack => 'Back';

  @override
  String get chatErrorPrefix => 'Error: ';

  @override
  String get chatErrorCancelled => 'Output was interrupted by the user';

  @override
  String get chatErrorProviderNotConfigured =>
      'Chat API is not configured. Open Settings to configure a provider.';

  @override
  String get chatErrorApiKeyNotConfigured =>
      'API key is not configured. Check Settings.';

  @override
  String get chatErrorServerConnection =>
      'Unable to connect to the server. Check your network connection and API address.';

  @override
  String get chatErrorNetworkConnection =>
      'Network connection failed. Check your network connection.';

  @override
  String get chatErrorTimeout =>
      'Connection timed out. The server did not respond.';

  @override
  String chatAttachmentImportFailed(String error) {
    return 'Import failed: $error';
  }

  @override
  String chatAttachmentCameraFailed(String error) {
    return 'Could not take a photo: $error';
  }

  @override
  String chatAttachmentGalleryUnsupportedPlatform(
    String platform,
    String error,
  ) {
    return '$platform does not support device gallery access: $error';
  }

  @override
  String get chatAttachmentWebPlatform => 'Web browser';

  @override
  String get chatAttachmentCurrentPlatform => 'This device';

  @override
  String get chatAttachmentGalleryPermissionHint =>
      'Grant photo library access permission and try again.';

  @override
  String get chatAttachmentBrowserPermissionHint =>
      'Allow this website to access files in your browser settings.';

  @override
  String get chatAttachmentGalleryFallbackHint =>
      'Check that your device supports gallery selection.';

  @override
  String chatAttachmentImageImportFailed(String error, String userHint) {
    return 'Could not import image: $error\n$userHint';
  }

  @override
  String chatAttachmentFileUnsupportedPlatform(String platform, String error) {
    return '$platform does not support file selection: $error';
  }

  @override
  String get chatAttachmentFilePermissionHint =>
      'Grant file access permission and try again.';

  @override
  String get chatAttachmentFileFallbackHint =>
      'Check that your device supports file selection.';

  @override
  String chatAttachmentFileImportFailed(String error, String userHint) {
    return 'Could not import file: $error\n$userHint';
  }

  @override
  String chatAttachmentImported(String fileName) {
    return 'Imported $fileName';
  }

  @override
  String chatAttachmentEditedImageSaveFailed(String error) {
    return 'Could not save the edited image: $error';
  }

  @override
  String get chatDataDetails => 'Data details';

  @override
  String get chatErrorDetailOcrDiagnostics => 'OCR Diagnostics';

  @override
  String get chatErrorDetailRequestUrl => 'Request URL';

  @override
  String get chatErrorDetailRequestHeaders => 'Request Headers';

  @override
  String get chatErrorDetailRequestBody => 'Request Body';

  @override
  String get chatErrorDetailStatusCode => 'Status Code';

  @override
  String get chatErrorDetailResponseHeaders => 'Response Headers';

  @override
  String get chatErrorDetailResponseBody => 'Response Body';

  @override
  String get chatErrorDetailEmpty => 'No detail data available';

  @override
  String chatErrorDetailOmittedContentMarker(int count) {
    return '[middle content omitted, $count characters]';
  }

  @override
  String get chatAudioPreviewClose => 'Close';

  @override
  String get chatPreviewClose => 'Close preview';

  @override
  String get actionBack => 'Back';

  @override
  String get chatCannotLoadFile => 'Unable to load file';

  @override
  String get taskFlowUiDiscardTitle => 'Discard unsaved changes?';

  @override
  String get taskFlowUiDiscardBody =>
      'All unsaved changes will be lost if you go back.';

  @override
  String get taskFlowUiContinueEditing => 'Continue editing';

  @override
  String get taskFlowUiDiscard => 'Discard';

  @override
  String get taskFlowUiUndo => 'Undo';

  @override
  String get taskFlowUiSave => 'Save';

  @override
  String get taskFlowUiNameHint => 'Enter a task flow name';

  @override
  String get taskFlowUiDescriptionHint => 'Add a description (optional)';

  @override
  String get taskFlowUiNameRequired => 'Enter a task flow name';

  @override
  String taskFlowUiStepRequired(Object index, Object message) {
    return 'Step $index: $message';
  }

  @override
  String taskFlowUiParameterRequired(Object block, Object parameter) {
    return '“$parameter” is required for “$block”';
  }

  @override
  String get taskFlowUiSaveFailed =>
      'Could not save. Your changes are still here. Try again.';

  @override
  String get taskFlowUiRetry => 'Retry';

  @override
  String get taskFlowUiUpdated => 'Task flow updated';

  @override
  String get taskFlowUiCreated => 'Task flow created';

  @override
  String get taskFlowUiTitle => 'Task Flow';

  @override
  String get taskFlowUiNotFound => 'Task not found';

  @override
  String get taskFlowUiBack => 'Back';

  @override
  String get taskFlowUiEdit => 'Edit';

  @override
  String taskFlowUiInput(Object label) {
    return 'Input ($label)';
  }

  @override
  String get taskFlowUiInputHint => 'Enter text or a link';

  @override
  String get taskFlowUiProcessingSteps => 'Processing steps';

  @override
  String get taskFlowUiStart => 'Start task flow';

  @override
  String get taskFlowUiNoInput =>
      'No inputs yet. Tap below to add a web resource URL.';

  @override
  String get taskFlowUiAddResource => 'Add web resource';

  @override
  String get taskFlowUiUrlHint => 'Enter a video or audio webpage URL';

  @override
  String get taskFlowUiDeleteInput => 'Remove this input';

  @override
  String get taskFlowUiHour => 'hr';

  @override
  String get taskFlowUiMinute => 'min';

  @override
  String get taskFlowUiSecond => 'sec';

  @override
  String get taskFlowUiPreview => 'Preview: ';

  @override
  String get taskFlowUiDurationFormat => 'hh:mm:ss';

  @override
  String get taskFlowUiDurationHint =>
      'Optional: filter video resources by duration. Leave blank to show all available resources.';

  @override
  String get taskFlowUiSelectImages => 'Select images (multiple)';

  @override
  String get taskFlowUiSelectAudio => 'Select audio (multiple)';

  @override
  String get taskFlowUiSelectFiles => 'Select files (multiple)';

  @override
  String get taskFlowUiSelectVideo => 'Select videos (multiple)';

  @override
  String get taskFlowUiRemove => 'Remove';

  @override
  String taskFlowUiRemovedFileCleanupFailed(Object error) {
    return 'Could not clean up the removed file: $error';
  }

  @override
  String get taskFlowUiInitialInput => '0. Initial input';

  @override
  String taskFlowUiInputType(Object type) {
    return 'Input type: $type';
  }

  @override
  String get taskFlowUiUserFlowInput =>
      'Input provided when the user runs the task flow';

  @override
  String taskFlowUiBlockInput(Object type) {
    return 'Input: $type';
  }

  @override
  String taskFlowUiBlockOutput(Object type) {
    return 'Output: $type';
  }

  @override
  String get taskFlowUiParameters => 'Parameters:';

  @override
  String get taskFlowUiClose => 'Close';

  @override
  String get taskFlowUiSelectAppImages =>
      'Select images from the app (multiple)';

  @override
  String get taskFlowUiNoImages => 'No images';

  @override
  String get taskFlowUiSelectAppAudio => 'Select audio from the app (multiple)';

  @override
  String get taskFlowUiNoAudio => 'No audio';

  @override
  String get taskFlowUiSelectAppVideo =>
      'Select videos from the app (multiple)';

  @override
  String get taskFlowUiNoVideo => 'No videos';

  @override
  String taskFlowUiFileSelectFailed(Object error) {
    return 'Could not select the file: $error';
  }

  @override
  String taskFlowUiFileTooLarge(Object limit, Object name) {
    return '“$name” exceeds $limit MB. Choose a smaller file.';
  }

  @override
  String taskFlowUiFileUnreadable(Object name) {
    return '“$name” is empty or unreadable';
  }

  @override
  String get taskFlowUiSomeFilesMissing =>
      'Some files are missing and were skipped';

  @override
  String taskFlowUiSelectedFilesUnavailable(int count) {
    return 'Unable to access $count selected file(s). Please select all files again.';
  }

  @override
  String get taskFlowUiQueuedOne => 'Task flow added to the queue';

  @override
  String taskFlowUiQueuedMany(Object count) {
    return 'Added $count task flows to the queue';
  }

  @override
  String get taskFlowUiRunTitle => 'This Run';

  @override
  String get taskFlowUiCancelBatch => 'Cancel entire batch';

  @override
  String get taskFlowUiRestoringRecords => 'Restoring task flow records…';

  @override
  String get taskFlowUiRecordsPaused =>
      'Could not load task flow records. Task actions are paused.';

  @override
  String get taskFlowUiRecordsCleared =>
      'Records for this run have been cleared';

  @override
  String taskFlowUiRunsFinished(Object finished, Object total) {
    return '$finished of $total runs finished';
  }

  @override
  String taskFlowUiRecordsRemoved(Object count) {
    return ' · $count records cleared';
  }

  @override
  String get taskFlowUiTemporaryFiles => 'Temporary intermediate files';

  @override
  String get taskFlowUiAddBlock => 'Add block';

  @override
  String taskFlowUiInsertBlockBefore(Object index) {
    return 'Insert block before step $index';
  }

  @override
  String get taskFlowUiIncompatibleAdjacentBlocks =>
      'No block is compatible with both adjacent steps. Adjust the adjacent steps first.';

  @override
  String taskFlowUiInsertBeforeStep(Object index) {
    return 'Insert before step $index';
  }

  @override
  String get taskFlowUiUnknown => 'Unknown';

  @override
  String get taskFlowUiChooseBlock => 'Choose a block';

  @override
  String get taskFlowUiInsertBlock => 'Insert block';

  @override
  String get taskFlowUiPreviousOutput => 'Previous step output';

  @override
  String taskFlowUiNextStepNeeds(Object label) {
    return '; next step needs: $label';
  }

  @override
  String get taskFlowUiNoCompatibleBlock =>
      'No block is compatible with the current type';

  @override
  String get taskFlowUiReplaceBlock => 'Replace block';

  @override
  String get taskFlowUiBlockCompatibility =>
      'You can only replace this with a block that has compatible input and output types.';

  @override
  String get taskFlowUiTemporaryCleanupTooltip =>
      'Clean up after the next step saves its result successfully; the final step is always kept.';

  @override
  String get taskFlowUiSetParameters => 'Set parameters';

  @override
  String get taskFlowUiReplace => 'Replace';

  @override
  String get taskFlowUiViewParameters => 'Tap to view parameters';

  @override
  String get taskFlowUiTapSetParameters => 'Tap to set parameters';

  @override
  String taskFlowUiUnknownBlockType(Object name) {
    return 'Unknown block: $name';
  }

  @override
  String get taskFlowUiBlockUnregistered => 'This block type is not registered';

  @override
  String taskFlowUiStepActions(Object index) {
    return 'Actions for step $index';
  }

  @override
  String get taskFlowUiInsertBefore => 'Insert before';

  @override
  String get taskFlowUiInsertAfter => 'Insert after';

  @override
  String get taskFlowUiCopyBlock => 'Duplicate block';

  @override
  String get taskFlowUiMoveUp => 'Move up';

  @override
  String get taskFlowUiMoveUpDisabled => 'Move up (already first)';

  @override
  String get taskFlowUiMoveDown => 'Move down';

  @override
  String get taskFlowUiMoveDownDisabled => 'Move down (already last)';

  @override
  String get taskFlowUiDeleteBlock => 'Delete block';

  @override
  String taskFlowUiInputLabel(Object label) {
    return 'Input: $label';
  }

  @override
  String taskFlowUiOutputLabel(Object label) {
    return 'Output: $label';
  }

  @override
  String taskFlowUiUnregisteredBlockType(Object name) {
    return 'Block type “$name” is not registered';
  }

  @override
  String taskFlowUiBlockSettings(Object label) {
    return '$label settings';
  }

  @override
  String get taskFlowUiSendToAssistant =>
      'The user message sent to the assistant is the previous step’s output';

  @override
  String get taskFlowUiTempSpaceInfo =>
      'This step outputs to the flow’s temporary space. Its output is cleaned up after the next step saves successfully. The original save folder is preserved and restored when temporary mode is disabled.';

  @override
  String get taskFlowUiNoExtraParameters =>
      'This block has no additional parameters';

  @override
  String get taskFlowUiCancel => 'Cancel';

  @override
  String get taskFlowUiConfirm => 'Confirm';

  @override
  String get taskFlowUiConfigureModelFirst => 'Configure a model first';

  @override
  String get taskFlowUiModelUnavailable =>
      'No model is selected or the model is unavailable. Select another model.';

  @override
  String taskFlowUiModelIndexed(Object index) {
    return 'Model $index';
  }

  @override
  String get taskFlowUiUnnamedProvider => 'Unnamed provider';

  @override
  String get taskFlowUiCustomModelParameters => 'Custom model parameters';

  @override
  String get taskFlowUiTtsVoiceMissing =>
      'No TTS models have configured voices. You can enter an ID manually.';

  @override
  String get taskFlowUiVoiceUnavailable =>
      'Voice is unavailable. Select another voice.';

  @override
  String get taskFlowUiSelectVoice => 'Select a voice';

  @override
  String get taskFlowUiAssistantUnavailable => 'Assistant unavailable';

  @override
  String get taskFlowUiAssistantUseCurrent =>
      'Not specified (use the currently selected assistant)';

  @override
  String get taskFlowUiAssistantDeleted =>
      'The configured assistant was deleted. Select another assistant.';

  @override
  String get taskFlowUiChooseAssistant => 'Choose an assistant';

  @override
  String get taskFlowUiOnlyCustomAssistants =>
      'Only “My Assistants” can be selected (add one in “Chat → Assistants”)';

  @override
  String get taskFlowUiMyAssistants => 'My Assistants';

  @override
  String get taskFlowUiNoCustomAssistants =>
      'No custom assistants yet. Create one in “Chat → Assistants”.';

  @override
  String get taskFlowUiYes => 'Yes';

  @override
  String get taskFlowUiNo => 'No';

  @override
  String get taskFlowUiDefaultRoot => 'Default (root folder)';

  @override
  String get taskFlowUiSelect => 'Select';

  @override
  String get taskFlowUiSelectSaveFolder => 'Choose a save folder';

  @override
  String get taskFlowUiCatCatchVideo => 'Video';

  @override
  String get taskFlowUiCatCatchAudio => 'Audio';

  @override
  String get taskFlowUiCatCatchEither =>
      'Video or audio (filter based on downstream steps)';

  @override
  String get taskFlowUiManual => 'Manual';

  @override
  String get taskFlowUiAutomatic => 'Automatic';

  @override
  String get taskFlowUiAutomaticPrompt => 'Automatic with confirmation';

  @override
  String get taskFlowUiEditTitle => 'Edit Task Flow';

  @override
  String get taskFlowUiCreateTitle => 'New Task Flow';

  @override
  String taskFlowUiStepNumber(Object index, Object message) {
    return 'Step $index: $message';
  }

  @override
  String taskFlowUiInputTypeValue(Object type) {
    return 'Input type: $type';
  }

  @override
  String taskFlowUiBlockInputValue(Object type) {
    return 'Input: $type';
  }

  @override
  String taskFlowUiBlockOutputValue(Object type) {
    return 'Output: $type';
  }

  @override
  String taskFlowUiCleanupError(Object error) {
    return 'Could not clean up the removed file: $error';
  }

  @override
  String taskFlowUiSelectFileError(Object error) {
    return 'Could not select the file: $error';
  }

  @override
  String taskFlowUiLargeFile(Object limit, Object name) {
    return '“$name” exceeds $limit MB. Choose a smaller file.';
  }

  @override
  String taskFlowUiUnreadableFile(Object name) {
    return '“$name” is empty or unreadable';
  }

  @override
  String get taskFlowUiTemporary => 'Temporary';

  @override
  String get taskFlowUiTemporaryFileHint =>
      'Temporary file (cleaned up after the next step succeeds)';

  @override
  String taskFlowUiUnregisteredBlock(Object name) {
    return 'Block type “$name” is not registered';
  }

  @override
  String taskFlowUiRunSummary(Object finished, Object total) {
    return '$finished of $total runs finished';
  }

  @override
  String taskFlowUiClearedRecordCount(Object count) {
    return ' · $count records cleared';
  }

  @override
  String taskFlowUiInputOutput(Object input, Object output) {
    return 'Input: $input → Output: $output';
  }

  @override
  String get unifiedTaskDownloadTag => 'Download';

  @override
  String get unifiedTaskGroupTag => 'Group';

  @override
  String get unifiedTaskSynthesisTag => 'Synthesis';

  @override
  String get unifiedTaskWaitingConfirmation => 'Awaiting confirmation';

  @override
  String get unifiedTaskUnread => 'Unread';

  @override
  String get taskFlowCardTag => 'Task Flow';

  @override
  String get taskFlowCardQueued => 'Queued (waiting for resources)';

  @override
  String taskFlowCardCompletedProgress(Object done, Object total) {
    return '$done of $total completed';
  }

  @override
  String taskFlowCardCountLabel(Object count, Object label) {
    return '$count $label';
  }

  @override
  String get taskFlowCardFailedLabel => 'failed';

  @override
  String get taskFlowCardSkippedLabel => 'skipped';

  @override
  String get taskFlowCardCancelledLabel => 'cancelled';

  @override
  String get taskFlowCardInterruptedLabel => 'interrupted';

  @override
  String get taskFlowCardCancelFlow => 'Cancel flow';

  @override
  String get taskFlowCardRetry => 'Retry';

  @override
  String get taskFlowCardCancelBatch => 'Cancel entire batch';

  @override
  String get taskFlowCardDelete => 'Delete';

  @override
  String get taskFlowCardRetryFlow => 'Retry task flow';

  @override
  String get taskFlowCardNoSnapshot =>
      'This run has no snapshot. It will start over using the current flow configuration.';

  @override
  String get taskFlowCardRetryInfo =>
      'Starting over downloads files and calls models again. Retry with the configuration used at launch, or explicitly choose the latest configuration. To reuse completed steps, choose “Continue this execution.”';

  @override
  String get taskFlowCardRunLatest => 'Run with latest configuration';

  @override
  String get taskFlowCardRetryOriginal => 'Retry with original configuration';

  @override
  String get taskFlowCardContinueExecution => 'Continue this execution';

  @override
  String get taskFlowCardRetryAsNew => 'Run again';

  @override
  String get taskFlowCheckpointTitle => 'Files and saved results';

  @override
  String taskFlowCheckpointLastSuccess(String step) {
    return 'Step result: $step';
  }

  @override
  String get taskFlowCheckpointInitialInput => 'Starting input';

  @override
  String get taskFlowCheckpointOutput => 'saved output';

  @override
  String taskFlowCheckpointMappedStep(String step) {
    return 'Item outcomes for $step';
  }

  @override
  String taskFlowCheckpointItem(int index, String source) {
    return 'Item $index · $source';
  }

  @override
  String taskFlowCheckpointUnavailable(String type) {
    return '$type · unavailable';
  }

  @override
  String taskFlowCheckpointMissingFile(String name) {
    return 'Saved file “$name” is unavailable. You can retry as a new execution.';
  }

  @override
  String get taskFlowCheckpointUnknownFile => 'file';

  @override
  String get taskFlowDetails => 'Details';

  @override
  String get taskFlowDetailsUnavailable =>
      'This task record is no longer available.';

  @override
  String get taskFlowDetailsProgress => 'Steps and item results';

  @override
  String get taskFlowDetailsFiles => 'Inputs and saved files';

  @override
  String get taskFlowTechnicalDetails => 'Technical details';

  @override
  String taskFlowTechnicalIds(String executionId, String flowId) {
    return 'Execution ID: $executionId\nFlow ID: $flowId';
  }

  @override
  String taskFlowTechnicalStatus(String status) {
    return 'Status: $status';
  }

  @override
  String get taskFlowDetailsCopied => 'Safe details copied';

  @override
  String get taskFlowDetailsCopySafe => 'Copy safe details';

  @override
  String get taskFlowCardDeleteRecord => 'Delete task flow record';

  @override
  String get taskFlowCardDeleteBatchConfirm =>
      'Deleting this run will cancel unfinished tasks in the batch and clear their subtask records. Delete?';

  @override
  String get taskFlowCardDeleteRunningConfirm =>
      'This flow is running. Deleting it will cancel its active tasks. Delete?';

  @override
  String get taskFlowCardDeleteRecordConfirm =>
      'Delete this flow record and its subtask records?';

  @override
  String get taskFlowCardDeleteConfirm => 'Delete this flow record?';

  @override
  String get taskFlowCardSaveCancelStateError =>
      'Could not save the flow cancellation state. Try deleting again.';

  @override
  String get taskFlowCardStillRunning =>
      'The flow is still running after cancellation.';

  @override
  String get taskFlowCardSaveDeleteStateError =>
      'Could not save the flow record deletion state. Try deleting again.';

  @override
  String get taskFlowCardConfirm => 'Confirm';

  @override
  String get taskFlowCardWaiting => 'Waiting';

  @override
  String get taskFlowCardRunning => 'Running';

  @override
  String get taskFlowCardPaused => 'Paused';

  @override
  String get taskFlowCardCompleted => 'Completed';

  @override
  String get taskFlowCardFailed => 'Failed';

  @override
  String get taskFlowCardCanceled => 'Canceled';

  @override
  String get taskFlowCardInterrupted => 'Interrupted';

  @override
  String get taskFlowCardSucceeded => 'Skipped';

  @override
  String get taskFlowCardPause => 'Pause flow';

  @override
  String get taskFlowCardResume => 'Resume flow';

  @override
  String get taskFlowCardResumeInterrupted => 'Resume from interrupted step';

  @override
  String get taskFlowCardCancel => 'Cancel';

  @override
  String get unifiedTaskType => 'Task type';

  @override
  String get unifiedTaskCreatedAt => 'Created';

  @override
  String get unifiedTaskCompletedAt => 'Completed';

  @override
  String get unifiedTaskResultStatus => 'Result status';

  @override
  String get unifiedTaskPartialResult =>
      'Partial result; content may be incomplete';

  @override
  String get unifiedTaskErrorDetails => 'Error details';

  @override
  String get unifiedTaskViewErrorDetails => 'View error details';

  @override
  String get unifiedTaskOcrPerImage => 'Recognize each image';

  @override
  String unifiedTaskOcrPageIndex(Object index) {
    return 'Image $index';
  }

  @override
  String get unifiedTaskOcrPending => 'Waiting to recognize';

  @override
  String get unifiedTaskOcrRunning => 'Recognizing';

  @override
  String get unifiedTaskCompleted => 'Completed';

  @override
  String get unifiedTaskIncomplete => 'Incomplete result';

  @override
  String get unifiedTaskOcrFailed => 'Recognition failed';

  @override
  String get unifiedTaskCancelled => 'Canceled';

  @override
  String get unifiedTaskWaitingStart => 'Waiting to start...';

  @override
  String get unifiedTaskSteps => 'Steps';

  @override
  String get unifiedTaskStartNow => 'Start now';

  @override
  String get unifiedTaskOpenFile => 'Open file';

  @override
  String get unifiedTaskRetrySave => 'Retry saving only';

  @override
  String get unifiedTaskRetryPartialSave => 'Retry saving partial result only';

  @override
  String get unifiedTaskSavePartialResult => 'Save partial result';

  @override
  String get unifiedTaskRetry => 'Retry';

  @override
  String get unifiedTaskCancel => 'Cancel';

  @override
  String get unifiedTaskDelete => 'Delete';

  @override
  String get unifiedTaskFormatUnsupported =>
      'Preview is not supported for this format';

  @override
  String unifiedTaskLoadFailed(Object error) {
    return 'Load failed: $error';
  }

  @override
  String unifiedTaskPlaybackFailed(Object error) {
    return 'Playback failed: $error';
  }

  @override
  String get unifiedTaskAudioFile => 'Audio file';

  @override
  String get unifiedTaskPreviewLoadFailed => 'Could not load preview';

  @override
  String get unifiedTaskUnknownSize => 'Unknown size';

  @override
  String get unifiedTaskUnnamedRecording => 'Untitled recording';

  @override
  String get unifiedTaskPause => 'Pause';

  @override
  String get unifiedTaskClearTask => 'Clear task';

  @override
  String get unifiedTaskContinue => 'Continue';

  @override
  String get unifiedTaskRemoveFromList => 'Remove from list';

  @override
  String get unifiedTaskSynthesisText => 'Synthesized text';

  @override
  String get unifiedTaskViewFullSynthesisText => 'View full synthesized text';

  @override
  String get unifiedTaskStatus => 'Status';

  @override
  String get unifiedTaskDetails => 'Details';

  @override
  String get unifiedTaskSynthesisError => 'Synthesis error details';

  @override
  String get unifiedTaskClose => 'Close';

  @override
  String get unifiedTaskRawRequestResponse => 'Raw request and response';

  @override
  String get unifiedTaskRawRequestBody => 'Raw request body:';

  @override
  String get unifiedTaskRawResponseBody => 'Raw response body:';

  @override
  String get commonJustNow => 'Just now';

  @override
  String commonMinutesAgo(Object count) {
    return '$count min ago';
  }

  @override
  String commonHoursAgo(Object count) {
    return '$count hr ago';
  }

  @override
  String unifiedDurationSeconds(Object seconds) {
    return '$seconds sec';
  }

  @override
  String unifiedDurationMinutesSeconds(Object minutes, Object seconds) {
    return '$minutes min $seconds sec';
  }

  @override
  String unifiedDurationHoursMinutes(Object hours, Object minutes) {
    return '$hours hr $minutes min';
  }

  @override
  String get unifiedTaskTypeOcr => 'Image text recognition';

  @override
  String get unifiedTaskTypeAsr => 'Audio transcription';

  @override
  String get unifiedTaskTypeAudioSeparation => 'Audio separation';

  @override
  String backgroundTaskGeneratedOcrTitle(Object basename) {
    return 'OCR: $basename';
  }

  @override
  String backgroundTaskGeneratedAudioSeparationTitle(Object basename) {
    return 'Audio separation: $basename';
  }

  @override
  String get unifiedTaskTypeChat => 'Assistant chat';

  @override
  String get unifiedTaskPlayAudio => 'Play audio';

  @override
  String get unifiedTaskPauseAudio => 'Pause audio';

  @override
  String get catcatchFlowActionNotStarted =>
      'Flow action did not start. Check the flow status and try again.';

  @override
  String catcatchFlowActionFailed(Object error) {
    return 'Flow action failed: $error';
  }

  @override
  String get catcatchWebViewRecoveryGuidance =>
      'Automatic page scanning timed out. Sign in or configure a user script on this page; after media is detected, choose Continue flow.';

  @override
  String get browserRecoveryContinue => 'Continue flow';

  @override
  String get catcatchSkipped => 'Skipped (nothing to process)';

  @override
  String catCatchDetailMediaResources(Object count) {
    return 'Found $count media resources';
  }

  @override
  String catCatchDetailResources(Object count) {
    return 'Found $count resources';
  }

  @override
  String catCatchDetailBrowserResources(Object count) {
    return 'Browser found $count resources';
  }

  @override
  String catCatchDetailPlaylistResources(Object total, Object segments) {
    return 'Found $total resources ($segments playlist segments)';
  }

  @override
  String catCatchDetailChooseResource(Object count) {
    return '$count resources found. Choose one.';
  }

  @override
  String get catCatchDetailAutoSelectFirst =>
      'Automatically selected result 1 and started downloading';

  @override
  String get catCatchDetailAutoSelectRemaining =>
      '1 result remains; started downloading automatically';

  @override
  String catCatchDetailSkipFormat(Object extension) {
    return 'Conversion skipped for .$extension; this format needs no conversion';
  }

  @override
  String get catCatchDetailSkipNoExtension =>
      'Conversion skipped; this format needs no conversion';

  @override
  String catCatchDetailDurationFiltered(
    Object duration,
    Object remaining,
    Object removed,
  ) {
    return 'After filtering for $duration, $remaining results remain ($removed unmatched resources excluded)';
  }

  @override
  String catCatchDetailDurationAllMatch(Object count, Object duration) {
    return 'All $count resources match the $duration duration filter';
  }

  @override
  String catCatchDurationHours(Object count) {
    return '${count}h';
  }

  @override
  String catCatchDurationMinutes(Object count) {
    return '${count}m';
  }

  @override
  String catCatchDurationSeconds(Object count) {
    return '${count}s';
  }

  @override
  String get catcatchRetryStep => 'Retry this step';

  @override
  String catcatchCollapseSegments(Object count) {
    return 'Hide $count segments';
  }

  @override
  String catcatchShowSegments(Object count) {
    return 'Show $count segments';
  }

  @override
  String catcatchSelectedResources(Object selected, Object total) {
    return '$selected of $total resources selected';
  }

  @override
  String catcatchDetectedMediaResources(Object count) {
    return '$count media resources detected';
  }

  @override
  String get catcatchFlowSelectOrCombine =>
      '(select one resource or combine an audio/video pair)';

  @override
  String get catcatchSelectMultiple => '(tap to select; multiple allowed)';

  @override
  String get catcatchWaitingForResources => 'Waiting for flow resources';

  @override
  String catcatchDownloadSelected(Object count) {
    return 'Download $count selected resources';
  }

  @override
  String get catcatchSelectResources => 'Select resources';

  @override
  String get catcatchPossibleSplit =>
      '⚠ Possible separate audio and video streams';

  @override
  String get catcatchSplitExplanation =>
      'These resources may be separate audio and video streams for the same video. You can combine them or download only one stream.';

  @override
  String get catcatchAudioStream => '🎵 Audio stream';

  @override
  String get catcatchVideoStream => '🎬 Video stream';

  @override
  String get catcatchMergeAudioVideo => 'Combine audio and video';

  @override
  String get catcatchVideoOnly => 'Video only';

  @override
  String get catcatchAudioOnly => 'Audio only';

  @override
  String get catcatchSegmentsPlaylistPreview =>
      'Preview segments using the playlist';

  @override
  String get catcatchPreviewAudio => 'Preview audio';

  @override
  String get catcatchPreviewVideo => 'Preview video';

  @override
  String catcatchDuration(Object duration) {
    return 'Duration: $duration';
  }

  @override
  String get catcatchSegment => 'Segment';

  @override
  String get catcatchPlaylist => 'Playlist';

  @override
  String get catcatchFullVideo => 'Full video';

  @override
  String get catcatchSeparateTracks => 'Separate tracks';

  @override
  String get catcatchPreviewPlaylistOnly => 'Preview using the playlist';

  @override
  String get catcatchPreviewUnsupported => 'Preview is not supported';

  @override
  String get catcatchUnknownFormat => 'Unknown format';

  @override
  String get catcatchNeedPlaylistProcessing => 'Playlist processing required';

  @override
  String get catcatchSpecialFormatDetected => 'Special format detected';

  @override
  String catcatchPlaylistInfo(Object format) {
    return 'This resource is a playlist ($format). It must be parsed and all segments downloaded and combined into a playable video.';
  }

  @override
  String catcatchFormatInfo(Object format) {
    return 'The downloaded file is in $format, not standard MP4. The built-in pure Dart remux engine will convert it to MP4 (TS/FLV/EV1 require no external dependencies).';
  }

  @override
  String get catcatchContinueBeforeConfirm =>
      'Resume the flow before confirming format handling';

  @override
  String get catcatchAutoProcess => 'Process automatically';

  @override
  String get catcatchKeepOriginalFormat => 'Keep original format';

  @override
  String get catcatchResumeSupported => 'Resume supported';

  @override
  String get catcatchResumeUnsupported => 'This site does not support resuming';

  @override
  String get catcatchPauseDownload => 'Pause download';

  @override
  String get catcatchResumeDownload => 'Resume download';

  @override
  String get catcatchRestartDownload => 'Download again';

  @override
  String get catcatchPendingFormatAction => 'Waiting for flow resources';

  @override
  String get quitDialogTitle => 'Quit app?';

  @override
  String quitDialogRunningTasks(Object count) {
    return '$count tasks are running. Quitting will interrupt them. Do you want to quit?';
  }

  @override
  String get quitDialogNoTasks => 'Do you want to quit Stroom?';

  @override
  String get quitDialogCancel => 'Cancel';

  @override
  String get quitDialogExit => 'Quit';

  @override
  String get searchPanelNewConversation => 'New conversation';

  @override
  String get searchPanelTitle => 'Search conversations';

  @override
  String get searchPanelHint => 'Enter a keyword...';

  @override
  String get searchPanelByTitle => 'Search titles';

  @override
  String get searchPanelByContent => 'Search content';

  @override
  String searchPanelResults(Object count) {
    return '$count results';
  }

  @override
  String get searchPanelPrompt => 'Enter a keyword to search';

  @override
  String get searchPanelNoResults => 'No matching conversations found';

  @override
  String get topicItemNew => 'New topic';

  @override
  String get topicItemUnpin => 'Unpin';

  @override
  String get topicItemPin => 'Pin';

  @override
  String get topicItemMarkUnread => 'Mark as unread';

  @override
  String get topicItemMarkRead => 'Mark as read';

  @override
  String get topicItemRename => 'Rename';

  @override
  String get topicItemAutoName => 'Auto name';

  @override
  String get topicItemDelete => 'Delete';

  @override
  String get galleryChoiceTitle => 'Choose an image source';

  @override
  String get galleryChoiceDevice => 'Device gallery';

  @override
  String get galleryChoiceDeviceDescription =>
      'Browse photos and videos on your device';

  @override
  String get galleryChoiceApp => 'App gallery';

  @override
  String get galleryChoiceAppDescription => 'Choose from the app gallery';

  @override
  String get appMediaUnreadable => 'Could not read file';

  @override
  String appMediaLoadError(Object error) {
    return 'Could not load files: $error';
  }

  @override
  String appMediaClearSelection(Object count) {
    return 'Clear ($count)';
  }

  @override
  String appMediaConfirmSelectionCount(Object count) {
    return 'Done ($count)';
  }

  @override
  String get appMediaConfirmSelection => 'Done';

  @override
  String get appMediaEmptyFolder => 'This folder is empty';

  @override
  String get appMediaRoot => 'Go to root folder';

  @override
  String appMediaParentFolder(Object name) {
    return 'Back: $name';
  }

  @override
  String appMediaSelectedFiles(Object count) {
    return '$count files selected';
  }

  @override
  String get chatAlbumPickerTitle => 'App album';

  @override
  String get chatAlbumPickerEmpty => 'No images available';

  @override
  String appAlbumPickerSelectedImages(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count images selected',
      one: '$count image selected',
    );
    return '$_temp0';
  }

  @override
  String get chatFilePickerTitle => 'Choose files';

  @override
  String get chatFilePickerTabText => 'Text';

  @override
  String get chatFilePickerTabImages => 'Images';

  @override
  String get chatFilePickerTabVideos => 'Videos';

  @override
  String get chatFilePickerTabAudio => 'Audio';

  @override
  String get chatFilePickerEmpty => 'No files available';

  @override
  String get chatFilePickerLoadFailed => 'Could not load files';

  @override
  String get chatVideoPickerTitle => 'Choose app videos';

  @override
  String get chatVideoPickerEmpty => 'No videos available';

  @override
  String get imagePreviewCrop => 'Crop';

  @override
  String get imagePreviewEdit => 'Edit';

  @override
  String get imagePreviewLoadFailed => 'Could not load image';

  @override
  String runningElapsed(Object elapsed) {
    return 'Running for $elapsed';
  }

  @override
  String get chatAttachmentFile => 'Attach file';

  @override
  String get chatAttachmentCamera => 'Take photo';

  @override
  String get chatAttachmentDeviceGallery => 'Device gallery';

  @override
  String get chatAttachmentDeviceFiles => 'Device files';

  @override
  String get chatAttachmentAppFiles => 'App files';

  @override
  String fileManagerTodayTime(Object time) {
    return 'Today $time';
  }

  @override
  String fileManagerYesterdayTime(Object time) {
    return 'Yesterday $time';
  }

  @override
  String fileManagerDaysAgoTime(Object days, Object time) {
    return '$days days ago $time';
  }

  @override
  String get markdownGenerating => 'Generating...';

  @override
  String get htmlPreview => 'Preview';

  @override
  String get htmlReturnToCard => 'Return to card';

  @override
  String get htmlGenerating => 'Generating...';

  @override
  String get htmlFullscreen => 'View fullscreen';

  @override
  String get htmlViewCode => 'View code';

  @override
  String get codeScrollToBottom => 'Scroll to bottom';

  @override
  String get codeSave => 'Save';

  @override
  String get codeDisableWrap => 'Disable wrapping';

  @override
  String get codeEnableWrap => 'Wrap lines';

  @override
  String codeCopyFailed(Object error) {
    return 'Copy failed: $error';
  }

  @override
  String get codeCopied => 'Copied';

  @override
  String get codeCopy => 'Copy';

  @override
  String get codeEmptySave => 'Code is empty and cannot be saved';

  @override
  String get codeSaveTitle => 'Save code';

  @override
  String codeSavedTo(Object path) {
    return 'Saved to: $path';
  }

  @override
  String codeSaveFailed(Object error) {
    return 'Save failed: $error';
  }

  @override
  String get fileManagerCopy => 'Copy';

  @override
  String get fileManagerMove => 'Move';

  @override
  String get fileManagerRename => 'Rename';

  @override
  String get fileManagerExport => 'Export';

  @override
  String get fileManagerDelete => 'Delete';

  @override
  String get fileManagerAncestorFolders => 'Ancestor folders';

  @override
  String get fileManagerRoot => 'Root';

  @override
  String fileManagerSelectedItems(Object count) {
    return '$count selected';
  }

  @override
  String get fileManagerSelectAll => 'Select all';

  @override
  String get fileManagerRenameUndo => 'Last batch rename result and undo';

  @override
  String fileManagerSortBy(Object field) {
    return 'Sort ($field)';
  }

  @override
  String get fileManagerSortCreated => 'Sort by created date';

  @override
  String get fileManagerSortModified => 'Sort by modified date';

  @override
  String get fileManagerSortName => 'Sort by name';

  @override
  String get fileManagerSortSize => 'Sort by size';

  @override
  String get fileManagerListView => 'List view';

  @override
  String get fileManagerThumbnailView => 'Thumbnail view';

  @override
  String get fileManagerCreateFolder => 'Create folder';

  @override
  String get fileManagerRefresh => 'Refresh list';

  @override
  String get fileManagerEmptyFolder => 'This folder is empty';

  @override
  String get fileManagerNoFiles => 'No files';

  @override
  String get fileManagerBackRoot => 'Back to root';

  @override
  String fileManagerBackFolder(Object name) {
    return 'Back: $name';
  }

  @override
  String get fileManagerMultiSelect => 'Select multiple';

  @override
  String get fileManagerOpen => 'Open';

  @override
  String get fileManagerPreview => 'Preview';

  @override
  String fileManagerFolderAndFilesCount(Object files, Object folders) {
    return '$files files, $folders subfolders';
  }

  @override
  String fileManagerSubfoldersCount(Object count) {
    return '$count subfolders';
  }

  @override
  String fileManagerFilesCount(Object count) {
    return '$count files';
  }

  @override
  String get fileManagerEmptyFolderLabel => 'Empty folder';

  @override
  String fileManagerFileExists(Object format, Object name) {
    return 'File “$name.$format” already exists';
  }

  @override
  String fileManagerRenameFailed(Object error) {
    return 'Rename failed: $error';
  }

  @override
  String get fileManagerChooseTargetFolder => 'Choose a destination folder';

  @override
  String get fileManagerAlreadyAtDestination =>
      'The file is already at the destination';

  @override
  String get fileManagerMoveNameConflict =>
      'A file with the same name already exists in the destination. Move canceled.';

  @override
  String fileManagerMoveFailed(Object error) {
    return 'Move failed: $error';
  }

  @override
  String get fileManagerChooseCopyDestination => 'Choose a folder to copy to';

  @override
  String fileManagerCopyFailed(Object error) {
    return 'Copy failed: $error';
  }

  @override
  String get fileManagerDeleteConfirmTitle => 'Confirm deletion';

  @override
  String get fileManagerDeleteFileConfirm =>
      'Delete this file? This action cannot be undone.';

  @override
  String get fileManagerCancel => 'Cancel';

  @override
  String fileManagerDeleteFailed(Object error) {
    return 'Delete failed: $error';
  }

  @override
  String get fileManagerFolderAlreadyThere =>
      'The folder is already at the destination. Operation canceled.';

  @override
  String get fileManagerFolderConflict =>
      'A folder with the same name exists at the destination, or the destination is inside the selected folder. Operation canceled.';

  @override
  String get fileManagerBatchDeleteTitle => 'Confirm bulk deletion';

  @override
  String fileManagerDeleteSelectedConfirm(Object count) {
    return 'Delete the $count selected items? This action cannot be undone.';
  }

  @override
  String fileManagerBatchDeleteFailed(Object error) {
    return 'Bulk delete failed: $error';
  }

  @override
  String get fileManagerExportConflict =>
      'Export paths for the selected files and folders conflict';

  @override
  String get fileManagerSelectedAlreadyThere =>
      'The selected file is already at the destination. Move canceled.';

  @override
  String fileManagerBatchMoveFailed(Object error) {
    return 'Bulk move failed: $error';
  }

  @override
  String get fileManagerCopyConflict =>
      'The selection contains files with duplicate names. Copy canceled; copy them one at a time.';

  @override
  String fileManagerBatchCopyFailed(Object error) {
    return 'Bulk copy failed: $error';
  }

  @override
  String get fileManagerClosedError => 'The file page is closed';

  @override
  String fileManagerBatchRenameFailed(Object error) {
    return 'Bulk rename failed: $error';
  }

  @override
  String get fileManagerFolderNameHint => 'Enter a folder name';

  @override
  String get fileManagerCreate => 'Create';

  @override
  String get fileManagerFolderExists => 'Folder already exists';

  @override
  String fileManagerCreateFolderFailed(Object error) {
    return 'Could not create folder: $error';
  }

  @override
  String fileManagerFolderCreated(Object name) {
    return 'Folder “$name” created';
  }

  @override
  String get fileManagerRenameFolderTitle => 'Rename folder';

  @override
  String get fileManagerNewNameHint => 'Enter a new name';

  @override
  String get fileManagerTargetFolderConflict =>
      'A folder with the same name already exists at the destination. Operation canceled.';

  @override
  String get fileManagerMoveFolderTitle => 'Move folder to…';

  @override
  String get fileManagerCopyFolderTitle => 'Copy folder to…';

  @override
  String get fileManagerFolderSelfConflict =>
      'A folder with the same name exists at the destination, or the destination is the folder itself. Operation canceled.';

  @override
  String fileManagerDeleteFolderConfirm(Object count, Object name) {
    return 'Delete folder “$name”? Its $count files will also be deleted.';
  }

  @override
  String fileManagerDeleteEmptyFolderConfirm(Object name) {
    return 'Delete empty folder “$name”?';
  }

  @override
  String get fileManagerDeleteFolderTitle => 'Confirm folder deletion';

  @override
  String fileManagerRefreshFailed(Object error) {
    return 'Refresh failed: $error';
  }

  @override
  String get fileManagerRefreshed => 'File list refreshed';

  @override
  String get fileManagerRenameFileTitle => 'Rename file';

  @override
  String get fileManagerFormat => 'Format';

  @override
  String get fileManagerFolderAtDestination =>
      'Folder is already at the destination';

  @override
  String get folderPickerTitle => 'Choose folder';

  @override
  String get folderPickerExists => 'Folder already exists';

  @override
  String folderPickerCreateFailed(Object error) {
    return 'Could not create folder: $error';
  }

  @override
  String folderPickerRefreshFailed(Object error) {
    return 'Could not refresh folder list: $error';
  }

  @override
  String get folderPickerInstruction =>
      'Click to select; double-click to open a folder';

  @override
  String get folderPickerFileName => 'File name';

  @override
  String get folderPickerFileNameHint => 'Enter a file name';

  @override
  String get folderPickerBack => 'Go up one level';

  @override
  String folderPickerPath(Object path) {
    return 'Root > $path';
  }

  @override
  String get folderPickerRoot => 'Root';

  @override
  String get folderPickerCurrentFolder => 'Current folder';

  @override
  String get folderPickerSubfolders => 'Subfolders';

  @override
  String get folderPickerNoFolders => 'No folders';

  @override
  String get folderPickerExistingFolders => 'Existing folders';

  @override
  String get folderPickerCreateNew => 'Create new folder';

  @override
  String get folderPickerFolderNameHint => 'Enter a folder name';

  @override
  String get folderPickerCancelCreate => 'Cancel creation';

  @override
  String get folderPickerCancel => 'Cancel';

  @override
  String get folderPickerConfirm => 'Done';

  @override
  String batchRunReadFailed(Object error) {
    return 'Could not read file list: $error';
  }

  @override
  String get batchRunPreparing => 'Preparing…';

  @override
  String get batchRunUndo => 'Undo';

  @override
  String get batchRunRename => 'Rename';

  @override
  String batchRunFailedAction(Object label) {
    return 'Could not $label';
  }

  @override
  String batchRunCompletedCount(Object count, Object label) {
    return '$label $count items';
  }

  @override
  String batchRunSummary(
    Object completed,
    Object failed,
    Object label,
    Object remaining,
  ) {
    return '$label: $completed succeeded, $failed failed, $remaining remaining';
  }

  @override
  String batchRunFailedItem(Object id, Object name) {
    return 'Failed: $id → $name';
  }

  @override
  String get batchRunReportCopied => 'Execution report copied';

  @override
  String get batchRunCopyFailed => 'Copy failed. Try again.';

  @override
  String batchRunWorking(Object label) {
    return '$label…';
  }

  @override
  String get batchRunTitle => 'Batch rename results';

  @override
  String get batchRunStoppedRetain =>
      'Stopping keeps completed items. You can undo them on the results page.';

  @override
  String get batchRunFailedRemaining =>
      'Failed; remaining items were not processed';

  @override
  String get batchRunUndoInfo =>
      'Undo restores the original names for items completed in this run. Undo is refused if the file list has changed since.';

  @override
  String get batchRunUncertain =>
      'Some item states could not be confirmed. Check the file list; automatic undo is unavailable to avoid overwriting files.';

  @override
  String get batchRunUndoing => 'Restoring original names…';

  @override
  String get batchRunStopping => 'Stopping…';

  @override
  String get batchRunStopRemaining => 'Stop remaining items';

  @override
  String get batchRunCopyReport => 'Copy report';

  @override
  String batchRunUndoRemaining(Object count) {
    return 'Continue undoing the remaining $count';
  }

  @override
  String get batchRunUndoCompleted => 'Undo completed renames';

  @override
  String get batchRunDone => 'Done';

  @override
  String get codeEditorTitle => 'Edit parameter value';

  @override
  String get codeEditorFormat => 'Format';

  @override
  String get codeEditorCancel => 'Cancel';

  @override
  String get codeEditorConfirm => 'OK';

  @override
  String get codeEditorInvalidJson => 'Invalid JSON. Fix it before saving.';

  @override
  String get codeEditorParamPath =>
      'Parameter name path (expanded into nested JSON when sent)';

  @override
  String codeEditorErrorPosition(String line, String column, String message) {
    return 'Line $line, column $column: $message';
  }

  @override
  String codeEditorJsonError(String message) {
    return 'JSON format error: $message';
  }

  @override
  String get codeEditorInvalidFormat => 'Invalid JSON format';

  @override
  String get toolCallCompacted => 'Compacted';

  @override
  String get mermaidSaveEmpty => 'Mermaid code is empty. Nothing to save.';

  @override
  String mermaidFolderLoadFailed(String error) {
    return 'Could not load folders: $error';
  }

  @override
  String get mermaidSaveTitle => 'Save Mermaid diagram';

  @override
  String get mermaidSaveHint => 'Choose or create a folder for the .mmd file';

  @override
  String get mermaidSaveFilenameHint =>
      'Enter a file name (.mmd is added automatically)';

  @override
  String get mermaidFilenameEmpty => 'File name cannot be empty';

  @override
  String mermaidSaveSuccess(String folder, String name) {
    return 'Saved to text storage: $folder/$name.mmd';
  }

  @override
  String mermaidSaveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String get mermaidPrepareEngine => 'Preparing rendering engine...';

  @override
  String get mermaidRetry => 'Retry';

  @override
  String get batchRuleEmpty => 'Cannot be empty';

  @override
  String get batchRuleNumber => 'Enter a number';

  @override
  String get batchRulePositive => 'Enter a number greater than 0';

  @override
  String batchRuleMin(String min) {
    return 'Must be at least $min';
  }

  @override
  String batchRuleMax(String max) {
    return 'Must be no greater than $max';
  }

  @override
  String get batchRulePrefix => 'Prefix';

  @override
  String get batchRuleSuffix => 'Suffix';

  @override
  String get batchRuleStart => 'Start';

  @override
  String get batchRuleStep => 'Step';

  @override
  String get batchRuleDigits => 'Digits';

  @override
  String get batchRuleSeparator => 'Separator';

  @override
  String get batchRuleRestartFolder => 'Restart numbering in each folder';

  @override
  String get batchRuleNumberHelp =>
      'Numbers follow preview order; excluded items do not use a number. Step can be negative or 0.';

  @override
  String get batchRuleFind => 'Find';

  @override
  String get batchRuleReplace => 'Replace with (leave empty to delete)';

  @override
  String get batchRuleCaseSensitive => 'Case sensitive';

  @override
  String get batchRuleRegex => 'Regular expression';

  @override
  String get batchRuleFirstOnly => 'Replace first match only';

  @override
  String get batchRuleRegexHelp =>
      'Capture groups: \$1, \$2; full match: \$0; literal \$: \$\$. Example: ^IMG_(\\d+)\$ → Photo_\$1';

  @override
  String get batchRuleFindRequired => 'Enter text to find to enable this rule.';

  @override
  String get batchRuleBeginning => 'Beginning';

  @override
  String get batchRuleEnd => 'End';

  @override
  String get batchRulePosition => 'Position';

  @override
  String get batchRuleInsertText => 'Text to insert';

  @override
  String get batchRuleBeforeChar => 'Before character N';

  @override
  String get batchRulePositionHelp =>
      'Positions start at 1; values beyond the end are appended. Combined emoji count as one character.';

  @override
  String get batchRuleFromBeginning => 'From beginning';

  @override
  String get batchRuleFromEnd => 'From end';

  @override
  String get batchRuleFromChar => 'Starting at character N';

  @override
  String get batchRuleCount => 'Count';

  @override
  String get batchRuleDeleteHelp =>
      'If deletion empties the name, a later insert rule must add text before execution.';

  @override
  String get batchRuleUpper => 'UPPERCASE';

  @override
  String get batchRuleLower => 'lowercase';

  @override
  String get batchRuleFirstUpper => 'Capitalize first letter';

  @override
  String get batchRuleTitleCase => 'Capitalize Each Word';

  @override
  String get batchRuleTemplate => 'New name template';

  @override
  String batchRuleTemplateHint(String n, String name) {
    return 'Course_${n}_$name';
  }

  @override
  String batchRuleTemplateHelp(
    String name,
    String n,
    String folder,
    String created,
    String modified,
    String ext,
  ) {
    return '$name original name · $n sequence · $folder folder name\n$created creation date · $modified modified date · $ext original extension\nDate format YYYY-MM-DD; missing dates are reported. The template replaces the whole base name; the extension is kept automatically.';
  }

  @override
  String get batchRuleTrim => 'Trim leading and trailing spaces';

  @override
  String get batchRuleCollapseSpaces =>
      'Replace consecutive spaces with one space';

  @override
  String get batchRuleActions => 'Rule actions';

  @override
  String get batchRuleDuplicate => 'Duplicate rule';

  @override
  String get batchRuleRemove => 'Delete rule';

  @override
  String get batchRuleMoveUp => 'Move rule up';

  @override
  String get batchRuleMoveDown => 'Move rule down';

  @override
  String get batchDlgSavePreset => 'Save preset';

  @override
  String get batchDlgPresetName => 'Preset name';

  @override
  String get batchDlgPresetHint =>
      'Saves rules and order, but not exclusions or manual names';

  @override
  String get batchDlgCancel => 'Cancel';

  @override
  String get batchDlgSave => 'Save';

  @override
  String get batchDlgOverwriteTitle => 'Overwrite existing preset?';

  @override
  String batchDlgOverwriteBody(String name) {
    return 'Update the rules in “$name”.';
  }

  @override
  String get batchDlgOverwrite => 'Overwrite';

  @override
  String get batchDlgManagePresets => 'Manage presets';

  @override
  String get batchDlgNoPresets => 'No saved presets';

  @override
  String get batchDlgDeletePreset => 'Delete preset';

  @override
  String get batchDlgDone => 'Done';

  @override
  String get batchDlgEditName => 'Edit name individually';

  @override
  String get batchDlgBaseName => 'Base name';

  @override
  String get batchDlgOverrideHelp => 'This name overrides the rule result';

  @override
  String batchDlgExtensionRetained(String extension) {
    return 'Extension .$extension is kept automatically';
  }

  @override
  String get batchDlgConfirm => 'Confirm';

  @override
  String get batchDlgHelp => 'Instructions';

  @override
  String get batchDlgClose => 'Close';

  @override
  String get batchDlgLoadPreset =>
      'Load preset (replaces rules and clears manual names)';

  @override
  String get batchDlgLoad => 'Load preset';

  @override
  String get batchDlgSaving => 'Saving…';

  @override
  String get batchDlgReset => 'Reset all rules and included items';

  @override
  String get batchDlgRuleInstructions =>
      'Rules run from top to bottom. Copy, move, or disable them. File extensions stay unchanged.';

  @override
  String get batchDlgSortName => 'Name';

  @override
  String get batchDlgSortCreated => 'Created';

  @override
  String get batchDlgSortModified => 'Modified';

  @override
  String get batchDlgSortSize => 'Size';

  @override
  String get batchDlgAscending => 'Ascending';

  @override
  String get batchDlgDescending => 'Descending';

  @override
  String get batchDlgFolderSort =>
      'Folders come first; same names are sorted by folder.';

  @override
  String get batchDlgAddRule => '＋ Add rule';

  @override
  String get batchDlgMaxRules => 'Maximum 50 rules';

  @override
  String get batchDlgPreviewWorking =>
      'Calculating preview… You can keep editing rules or cancel.';

  @override
  String get batchDlgSearch => 'Search original name, new name, or folder';

  @override
  String get batchDlgFilterAll => 'All';

  @override
  String get batchDlgFilterChanged => 'Changed';

  @override
  String get batchDlgFilterErrors => 'Issues';

  @override
  String get batchDlgFilterUnchanged => 'Unchanged';

  @override
  String get batchDlgFilterExcluded => 'Excluded';

  @override
  String get batchDlgParticipants => 'Choose included items';

  @override
  String get batchDlgIncludeAll => 'Include all';

  @override
  String get batchDlgOnlyFiles => 'Files only';

  @override
  String get batchDlgOnlyFolders => 'Folders only';

  @override
  String get batchDlgExcludeAll => 'Exclude all';

  @override
  String get batchDlgScope => 'Included items';

  @override
  String get batchDlgCopyList => 'Copy list';

  @override
  String get batchDlgConflictBlock => 'Name conflict: block execution';

  @override
  String get batchDlgConflictSuffix => 'Name conflict: append (2), (3)…';

  @override
  String get batchDlgNoMatches => 'No items match the filter';

  @override
  String get batchDlgRoot => 'Root';

  @override
  String get batchDlgFile => 'File';

  @override
  String get batchDlgFolder => 'Folder';

  @override
  String batchDlgTargetFolder(String folder) {
    return 'Target folder: $folder';
  }

  @override
  String get batchDlgEditNameTooltip => 'Edit name individually';

  @override
  String get batchDlgRestoreNameTooltip => 'Restore rule-generated name';

  @override
  String get batchDlgCopied => 'Full preview list copied (CSV)';

  @override
  String get batchDlgCopyFailed => 'Copy failed. Try again.';

  @override
  String get batchDlgHelpTitle => 'Batch rename instructions';

  @override
  String get batchDlgHelpDismiss => 'Got it';

  @override
  String get batchDlgRulesTab => 'Rules';

  @override
  String batchDlgPreviewTab(String count) {
    return 'Preview ($count)';
  }

  @override
  String batchDlgRenameCount(String count) {
    return 'Rename $count items';
  }

  @override
  String get batchDlgPresetLoadFailed =>
      'Could not load presets. You can still edit and run rules.';

  @override
  String get batchDlgPreviewFailed =>
      'Could not calculate preview. Adjust the rules and try again.';

  @override
  String batchDlgSavedName(String name) {
    return 'Preset saved: $name';
  }

  @override
  String batchDlgSaveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String get batchDlgPresetWriteFailed => 'The preset could not be saved.';

  @override
  String batchDlgDeleteFailed(String error) {
    return 'Delete failed: $error';
  }

  @override
  String get batchDlgSavePresetFallback => 'Save preset';

  @override
  String batchDlgPreviewSummary(
    String changes,
    String conflicts,
    String excluded,
  ) {
    return 'Preview · $changes changes · $conflicts issues · $excluded excluded';
  }

  @override
  String get batchDlgInvalidInput =>
      'Fix invalid rule inputs. The preview does not include them yet.';

  @override
  String get batchDlgConflictError =>
      'Conflicts or invalid names prevent applying. Adjust the rules.';

  @override
  String get batchDlgManualNameStatus => 'Manual name';

  @override
  String get batchDlgPendingRename => 'Ready to rename';

  @override
  String get batchDlgCsvHeader =>
      'Original path,Original name,Target path,Status';

  @override
  String get batchDlgHelpBody =>
      '1. Choose a preset or enable rules, then copy rules and adjust their order as needed.\n\n2. The preview shows the names that will be used. Search and filters affect display only. Unchecking an item excludes it and recalculates numbering. Edit a name individually or restore the rule result.\n\n3. Resolve all issues before running. Automatic suffixes handle duplicate names without overwriting files. Rename folders that exchange names in separate batches.\n\n4. You can stop later items during execution; the current item finishes first. The results page shows completed changes and lets you undo them. Undo is blocked if the list has changed since execution.\n\nThis changes names and folder paths only; file contents and extensions stay unchanged. Renaming a parent folder does not prevent checked children from being renamed, and renaming a parent moves its children with it.';

  @override
  String batchDlgPreviewCount(String count) {
    return 'Preview ($count)';
  }

  @override
  String get batchBuiltinPhoto => 'Photos: date and number';

  @override
  String get batchBuiltinCourse => 'Courses: consistent name and number';

  @override
  String get batchBuiltinDownloads => 'Downloads: clean whitespace';

  @override
  String get taskListDetail => 'Details';

  @override
  String get taskListOwnershipChecking => 'Confirming task ownership';

  @override
  String get taskListOwnershipFailed =>
      'Could not read task flow record; actions are unavailable';

  @override
  String get taskListViewFlow => 'View task flow';

  @override
  String get taskListPause => 'Pause';

  @override
  String get taskListClear => 'Clear task';

  @override
  String get taskListResume => 'Resume';

  @override
  String get taskListRetry => 'Retry';

  @override
  String get taskListDismissError => 'Dismiss error';

  @override
  String get taskListRemove => 'Remove from list';

  @override
  String get taskListSynthesisErrorTitle => 'Synthesis error details';

  @override
  String get taskListClose => 'Close';

  @override
  String get taskListOriginalExchange => 'Original request and response';

  @override
  String get taskListOriginalRequest => 'Original request body:';

  @override
  String get taskListOriginalResponse => 'Original response body:';

  @override
  String get taskFlowIoTypeText => 'Text';

  @override
  String get taskFlowIoTypeAudio => 'Audio';

  @override
  String get taskFlowIoTypeVideo => 'Video';

  @override
  String get taskFlowIoTypeImage => 'Image';

  @override
  String get taskFlowIoTypeLink => 'Link';

  @override
  String get taskFlowIoTypeFile => 'File';

  @override
  String get taskFlowIoTypeAny => 'Any';

  @override
  String get mermaidZoomOut => 'Zoom out';

  @override
  String get mermaidZoomIn => 'Zoom in';

  @override
  String get mermaidFullscreen => 'Fullscreen';

  @override
  String get mermaidSaveButton => 'Save';

  @override
  String get mermaidSourceButton => 'View source';

  @override
  String get mermaidDiagramSemantic => 'View diagram';

  @override
  String get taskFlowCardCatCatchDeletePersistError =>
      'Could not save CatCatch child task deletion state. Try again.';

  @override
  String get taskFlowCardSynthesisDeletePersistError =>
      'Could not save synthesis child task deletion state. Try again.';

  @override
  String get taskFlowCardBackgroundDeletePersistError =>
      'Could not save background child task deletion state. Try again.';

  @override
  String get mathParseError => 'Math parse error';

  @override
  String get mermaidEmptyPlaceholder => 'No Mermaid code to render';

  @override
  String get mathClose => 'Close';

  @override
  String get mermaidLoadTimeout =>
      'Mermaid loading timed out. Check your network and try again.';

  @override
  String get mermaidCdnLoadFailed =>
      'Could not load Mermaid. Check your network connection and try again.';

  @override
  String get mermaidLoadingDiagram => 'Loading diagram…';

  @override
  String get mermaidEngineInitFailed =>
      'Could not initialize the diagram renderer. Try again.';

  @override
  String get mermaidPageTimeout => 'Page load timed out. Try again.';

  @override
  String get mermaidCodeLoadFailed => 'Could not load diagram code. Try again.';

  @override
  String mermaidPageLoadFailed(String description) {
    return 'Page load failed: $description';
  }

  @override
  String get mermaidLoadingEngine => 'Loading rendering engine…';

  @override
  String get mermaidRenderErrorTitle => 'Diagram rendering error';

  @override
  String get taskFlowOutputVideoAudioDownstream =>
      'Video or audio (filtered by downstream)';

  @override
  String get taskFlowOutputUnknown => 'Unknown';

  @override
  String batchRunCancelledSummary(
    String label,
    String completed,
    String failed,
    String remaining,
  ) {
    return '$label stopped: $completed succeeded, $failed failed, $remaining remaining';
  }

  @override
  String mermaidRenderErrorPrefix(String message) {
    return 'Mermaid render error: $message';
  }

  @override
  String mermaidInitializeErrorPrefix(String message) {
    return 'Mermaid initialization error: $message';
  }

  @override
  String get mermaidResourceError =>
      'A resource in the Mermaid diagram failed to load.';

  @override
  String get taskFlowParamRecognitionModel => 'Recognition model';

  @override
  String get taskFlowParamSynthesisModel => 'Synthesis model';

  @override
  String get taskFlowParamSaveFolder => 'Save folder';

  @override
  String get taskFlowParamResourceSelection => 'Resource selection';

  @override
  String get taskFlowParamOutputType => 'Output type';

  @override
  String get taskFlowParamVideoFolder => 'Video save folder';

  @override
  String get taskFlowParamAudioFolder => 'Audio save folder';

  @override
  String get taskFlowParamExpectedDuration => 'Expected duration';

  @override
  String get taskFlowParamVoice => 'Voice';

  @override
  String get taskFlowParamSpeechRate => 'Speech rate';

  @override
  String get taskFlowParamAssistant => 'Assistant';

  @override
  String get taskFlowHintResourceSelection =>
      'Manual mode lets you choose. Automatic mode follows the existing rules. Ask when ambiguous selects automatically only when there is one safe choice; otherwise it opens the resource list for confirmation.';

  @override
  String get taskFlowHintOutputType =>
      'Choose video or audio explicitly. Follow downstream filters resources by the next block’s input type. If the next block accepts both types or there is no next block, both types are kept.';

  @override
  String get taskFlowHintExpectedDuration =>
      'Filter resources by video duration. Leave blank to skip filtering.';

  @override
  String get taskFlowHintVoice =>
      'Choose a voice. The matching synthesis model is selected automatically.';

  @override
  String get taskFlowUiUnsupportedBlockStep =>
      'This block type is no longer supported. Replace it or remove this step.';

  @override
  String taskFlowUiDownstreamTypeMismatch(String requiredType) {
    return 'The next block requires $requiredType. The downloader can output video or audio. Change the next step or output policy.';
  }

  @override
  String taskFlowUiAnyTypeMismatch(String source, String block) {
    return '$source has any type, but “$block” needs an explicit text, link, image, audio, video, or file type. Change the input type, move or replace the block, or undo the change.';
  }

  @override
  String taskFlowUiTypeMismatch(
    String source,
    String actualType,
    String block,
    String requiredType,
  ) {
    return '$source has $actualType, but “$block” requires $requiredType. Change the input type, move or replace the block, or undo the change.';
  }

  @override
  String get fileManagerSortFieldCreated => 'Created date';

  @override
  String get fileManagerSortFieldModified => 'Modified date';

  @override
  String get fileManagerSortFieldName => 'Name';

  @override
  String get fileManagerSortFieldSize => 'Size';

  @override
  String get fileManagerSortDateNewest => 'newest first';

  @override
  String get fileManagerSortDateOldest => 'oldest first';

  @override
  String get fileManagerSortSizeLargest => 'largest first';

  @override
  String get fileManagerSortSizeSmallest => 'smallest first';

  @override
  String get catcatchStatusRunning => 'Running';

  @override
  String get catcatchStatusCompleted => 'Completed';

  @override
  String get catcatchStatusFailed => 'Failed';

  @override
  String get catcatchStatusPaused => 'Paused';

  @override
  String get catcatchStatusWaiting => 'Waiting';

  @override
  String get catcatchStepFetching => 'Fetching webpage';

  @override
  String get catcatchStepAnalyzing => 'Analyzing media';

  @override
  String get catcatchStepParsingPlaylist => 'Parsing playlist';

  @override
  String get catcatchStepFiltering => 'Filtering by duration';

  @override
  String get catcatchStepUserSelecting => 'Waiting for selection';

  @override
  String get catcatchStepDownloading => 'Downloading';

  @override
  String get catcatchStepConverting => 'Converting/merging';

  @override
  String get catcatchStepSaving => 'Saving locally';

  @override
  String get bgStepConnectServer => 'Connecting to server';

  @override
  String get bgStepUploadImage => 'Uploading images';

  @override
  String get bgStepWaitRecognition => 'Waiting for recognition';

  @override
  String get bgStepParseResult => 'Parsing result';

  @override
  String get bgStepSaveFile => 'Saving file';

  @override
  String get bgStepUploadAudio => 'Uploading audio';

  @override
  String get bgStepTranscribing => 'Transcribing';

  @override
  String get bgStepReceiveResult => 'Receiving result';

  @override
  String get bgStepSeparateAudio => 'Separating audio';

  @override
  String get bgStepSaveToFile => 'Saving to file';

  @override
  String get bgStepSendRequest => 'Sending request';

  @override
  String get bgStepWaitReply => 'Waiting for reply';

  @override
  String get fileManagerSortNameAscending => 'A to Z';

  @override
  String get fileManagerSortNameDescending => 'Z to A';

  @override
  String get taskFlowValidationNoSteps =>
      'This task flow has no steps. Add a block first.';

  @override
  String get taskFlowValidationInputRequired =>
      'Add at least one input to run this task flow.';

  @override
  String get taskFlowValidationFlowRemoved =>
      'This task flow was deleted. Select it again.';

  @override
  String get taskFlowValidationInputTypeChanged =>
      'The initial input type changed. Choose the run input again.';

  @override
  String get taskFlowValidationSnapshotMissing =>
      'This older record has no run snapshot. Retry using the latest configuration.';

  @override
  String get taskFlowValidationAssistantModelMissing =>
      'The assistant model is missing or unavailable. Select a model on the chat page or set a default model for the assistant.';

  @override
  String get taskFlowValidationSavedFileUnavailable =>
      'A saved step file is missing, empty, or unreadable. Run the task flow again.';

  @override
  String get taskFlowValidationUnsupportedBlock =>
      'This block type is no longer supported. Replace or remove this step.';

  @override
  String taskFlowValidationDownstreamMismatch(String requiredType) {
    return 'The next block requires $requiredType. The downloader can output audio or video. Change the next step or output policy.';
  }

  @override
  String taskFlowValidationRequiredParameter(String parameter, String block) {
    return '“$parameter” is required for “$block”. Configure it in the block settings.';
  }

  @override
  String taskFlowValidationLegacyModel(String block) {
    return 'The legacy model selection needs confirmation. Choose the model again in “$block” settings.';
  }

  @override
  String taskFlowValidationModelUnavailable(String block) {
    return 'The model is missing or unavailable from its provider. Choose it again in “$block” settings and check the provider URL and key.';
  }

  @override
  String taskFlowValidationAssistantUnavailable(String block) {
    return 'The assistant is missing or was deleted. Choose it again in “$block” settings.';
  }

  @override
  String get taskFlowValidationAssistantModelUnavailable =>
      'The assistant model was deleted or its provider configuration is unavailable. Choose a model again in assistant settings.';

  @override
  String taskFlowValidationPolicyInvalid(String block) {
    return 'The resource selection policy or output type is invalid. Choose it again in “$block” settings.';
  }

  @override
  String taskFlowValidationOutputInvalid(String block) {
    return 'The output type is invalid. Choose it again in “$block” settings.';
  }

  @override
  String taskFlowValidationResourcePolicyInvalid(String block) {
    return 'The resource selection policy is invalid. Choose it again in “$block” settings.';
  }

  @override
  String taskFlowValidationInputFileUnavailable(String index) {
    return 'Input $index: The file is missing, empty, or unreadable. Choose it again.';
  }

  @override
  String taskFlowValidationInputUrlInvalid(String index) {
    return 'Input $index: Enter a valid HTTP or HTTPS link.';
  }

  @override
  String taskFlowValidationInputError(String index, String error) {
    return 'Input $index: $error';
  }

  @override
  String get batchRuleValidationMaxRules => 'At most 50 rules are allowed.';

  @override
  String get batchRuleValidationDigits =>
      'The number of digits must be from 1 to 12.';

  @override
  String get batchRuleValidationNumberRange =>
      'The starting number and step must be within ±999,999,999.';

  @override
  String get batchRuleValidationReplacementLength =>
      'The replacement rule is too long.';

  @override
  String get batchRuleValidationRegex => 'The regular expression is invalid.';

  @override
  String get batchRuleValidationDeleteIndex =>
      'The deletion position must start at 1.';

  @override
  String get batchRuleValidationInsertLength =>
      'The inserted text is too long.';

  @override
  String get batchRuleValidationTemplateNumber =>
      'Invalid template number settings: digits must be 1 to 12 and start/step within ±999,999,999.';

  @override
  String get batchRuleValidationTemplateLength => 'The template is too long.';

  @override
  String get batchRuleValidationTemplateVariable =>
      'Unknown template variable or an unclosed brace.';

  @override
  String get batchRuleTypeNumber => 'Add numbering';

  @override
  String get batchRuleTypeReplace => 'Find and replace';

  @override
  String get batchRuleTypeInsert => 'Insert text';

  @override
  String get batchRuleTypeDelete => 'Delete characters';

  @override
  String get batchRuleTypeCase => 'Change case';

  @override
  String get batchRuleTypeTemplate => 'Name template';

  @override
  String get batchRuleTypeCleanup => 'Clean whitespace';

  @override
  String taskFlowValidationInputEmpty(String index) {
    return 'Input $index: Enter text or choose a file.';
  }

  @override
  String taskFlowValidationImageTooLarge(String index) {
    return 'Input $index: The image is over 20 MB. Choose a smaller image.';
  }

  @override
  String taskFlowValidationAttachmentTooLarge(String index) {
    return 'Input $index: The attachment is over 10 MB. Choose a smaller file.';
  }

  @override
  String taskFlowValidationFileTypeMismatch(
    String index,
    String actualType,
    String requiredType,
  ) {
    return 'Input $index: The file is $actualType, but $requiredType is required. Choose another file.';
  }

  @override
  String taskFlowValidationSvgUnsupported(String index) {
    return 'Input $index: Assistant chat does not support SVG image attachments. Convert it to PNG or JPEG.';
  }

  @override
  String taskFlowValidationImageMimeUnsupported(String index, String mime) {
    return 'Input $index: Assistant chat does not support $mime image attachments. Convert it to PNG, JPEG, GIF, or WebP.';
  }

  @override
  String taskFlowValidationAudioMimeUnsupported(String index, String mime) {
    return 'Input $index: Assistant chat does not support $mime audio attachments. Convert it to MP3, WAV, or M4A.';
  }

  @override
  String taskFlowValidationEndpointMediaUnsupported(String index, String type) {
    return 'Input $index: This Anthropic chat format does not support $type attachments. Choose an assistant that supports this media.';
  }

  @override
  String taskFlowValidationEndpointPdfOnly(String index) {
    return 'Input $index: This Anthropic chat format supports only image and PDF attachments. Choose a supported file.';
  }

  @override
  String taskFlowValidationImageCompressionFailed(String index) {
    return 'Input $index: Assistant chat could not compress the image below 10 MB. Choose a smaller image.';
  }

  @override
  String taskFlowValidationTextEncodingFailed(String index) {
    return 'Input $index: The text attachment is not valid UTF-8. Convert it and try again.';
  }

  @override
  String get assistantParamValueTypeString => 'String';

  @override
  String get assistantParamValueTypeNumber => 'Number';

  @override
  String get assistantParamValueTypeBoolean => 'Boolean';

  @override
  String get assistantParamValueTypeJson => 'JSON';

  @override
  String get providerRequiredFields =>
      'Provider name, API URL, and key are required.';

  @override
  String get providerJsonSizePositive =>
      'Request JSON size must be a positive MiB value.';

  @override
  String get providerCustomParamRequired =>
      'Custom parameter name and value are required.';

  @override
  String providerParamNameInvalid(String name) {
    return 'Parameter name is invalid (dot-separated segments cannot be empty): $name';
  }

  @override
  String providerParamAlreadyExists(String name) {
    return 'Parameter already exists: $name';
  }

  @override
  String providerParamInvalidJson(String name, String value) {
    return 'Default value for parameter \"$name\" is not valid JSON: $value';
  }

  @override
  String providerParamOptionsRequired(String name) {
    return 'Numeric options for parameter \"$name\" cannot be empty.';
  }

  @override
  String providerParamInvalidNumber(String name, String value) {
    return 'Value for parameter \"$name\" is not a valid number: $value';
  }

  @override
  String get providerReasoningIncomplete =>
      'Complete the reasoning toggle before enabling other reasoning parameters.';

  @override
  String providerReasoningError(String error) {
    return 'Reasoning parameter error: $error';
  }

  @override
  String providerParamNameConflict(String name) {
    return 'Reasoning and custom parameters have the same name: $name';
  }

  @override
  String get providerMaxTokensMissing =>
      'Maximum output tokens is enabled, but no value was entered.';

  @override
  String get providerMaxTokensPositive =>
      'Maximum output tokens must be a positive integer.';

  @override
  String get providerSeedInteger => 'Random seed must be an integer.';

  @override
  String get providerNotConfigured => 'Not set';

  @override
  String get providerAudioChunkingTitle => 'Audio chunking';

  @override
  String get providerAudioChunkingHint =>
      'Smart chunking analyzes the audio and candidate cuts, preferring sentence endings. Chunks do not overlap.';

  @override
  String get providerChunkingMode => 'Chunking method';

  @override
  String get providerChunkNone => 'No chunking';

  @override
  String get providerChunkSmart => 'Smart chunking (recommended)';

  @override
  String get providerChunkFixedDuration => 'Fixed-duration chunks';

  @override
  String get providerChunkFixedSize => 'Fixed-size chunks';

  @override
  String get providerCompressionAuto => 'Automatic · lossless preferred';

  @override
  String get providerCompressionAutoDescription =>
      'Sends the original when it fits the limit; tries lossless FLAC when it exceeds the limit.';

  @override
  String get providerCompressionTitle => 'Compression encoding';

  @override
  String get providerCompressionHint =>
      'When enabled, the general fallback first compresses the full WAV. If the encoded file or request body still exceeds the limit, the source PCM is chunked and encoded. Chunks are encoded again as they are sent to keep memory use bounded.';

  @override
  String get providerCompressionMode => 'Compression method';

  @override
  String get providerCompressionNone => 'None (send as is)';

  @override
  String get providerCompressionAdpcm => 'ADPCM (~4x compression)';

  @override
  String get providerCompressionFlac => 'FLAC (lossless, ~2x, recommended)';

  @override
  String get providerCompressionAdpcmDescription =>
      'IMA ADPCM, lossy 4:1 compression. Pure Dart implementation; audio quality suits transcription.';

  @override
  String get providerCompressionFlacDescription =>
      'Lossless FLAC compression, implemented in pure Dart. Reduces size by about half.';

  @override
  String get providerCompressionWavDescription =>
      'No compression; send as a WAV file.';

  @override
  String get providerLlmParams => 'LLM parameters';

  @override
  String get providerEnabledParamsHelp =>
      'Enabled parameters are sent as defaults in API requests.';

  @override
  String get providerTemperatureLabel => 'Temperature';

  @override
  String get providerTemperatureHelp =>
      'Controls output randomness; higher values are more creative.';

  @override
  String get providerTopPHelp =>
      'Nucleus sampling parameter that controls cumulative probability for word selection.';

  @override
  String get providerFrequencyPenaltyLabel => 'Frequency penalty';

  @override
  String get providerFrequencyPenaltyHelp =>
      'Reduces repeated words; negative values increase repetition.';

  @override
  String get providerPresencePenaltyLabel => 'Presence penalty';

  @override
  String get providerPresencePenaltyHelp =>
      'Encourages new topics; negative values encourage returning to previous topics.';

  @override
  String get providerMaxOutputTokensLabel => 'Maximum output tokens';

  @override
  String providerOptionalExample(String example) {
    return 'Optional, e.g. $example';
  }

  @override
  String get providerResponseTokensHelp =>
      'Maximum number of tokens generated per response.';

  @override
  String get providerSeedLabel => 'Random seed';

  @override
  String get providerSeedHelp => 'Set this to make output reproducible.';

  @override
  String get providerChunkSmartDescription =>
      'Analyzes audio and candidate cuts, preferring sentence endings or long silences without overlap. Defaults: 20s minimum / 45s target / 60s maximum. Used only by the general fallback; compression chunking supports PCM WAV only.';

  @override
  String get providerChunkDurationDescription =>
      'Splits every N seconds (60 by default). Simple, but may cut off speech. Used only by the general fallback; compression chunking supports PCM WAV only.';

  @override
  String get providerChunkSizeDescription =>
      'Initially splits by audio data size, then refines by encoded file and request body size. Used only by the general fallback; compression chunking supports PCM WAV only.';

  @override
  String get providerChunkNoneDescription =>
      'No chunking. The file is rejected if it exceeds the limit after full compression.';

  @override
  String get providerNameLabel => 'Provider name';

  @override
  String get providerNameHint => 'Enter provider name';

  @override
  String get providerApiUrlLabel => 'API URL';

  @override
  String get providerApiUrlHint => 'Enter the full API endpoint URL';

  @override
  String providerApiKeyHint(String hint) {
    return 'Hint: $hint';
  }

  @override
  String get providerEndpointTypeLabel => 'Endpoint type';

  @override
  String get providerEndpointOpenAi => 'OpenAI compatible (Chat Completions)';

  @override
  String get providerEndpointAnthropic => 'Anthropic format (Messages API)';

  @override
  String get providerAnthropicEndpointHelp =>
      'Uses the official Anthropic Messages API format (x-api-key header). API URL example: https://api.anthropic.com/v1/messages';

  @override
  String get providerOpenAiEndpointHelp =>
      'Uses the official OpenAI Chat Completions compatible format (Bearer header). API URL example: https://api.openai.com/v1/chat/completions';

  @override
  String get providerRequestJsonDefault => 'Default request JSON size';

  @override
  String get providerUseAppDefault => 'Leave empty to use the app default';

  @override
  String get providerModelJsonBudgetHelp =>
      'Models can override this value. If neither the provider nor model sets it, the default is 20 MiB.';

  @override
  String get providerRequestParamsHelp =>
      'Requests use all enabled provider and model parameters. When names overlap, the model value takes precedence.';

  @override
  String get providerUploadSettings => 'Upload settings';

  @override
  String get providerUploadMethodHelp =>
      'Audio upload methods and size limits vary by provider.';

  @override
  String get providerUploadMethod => 'Upload method';

  @override
  String get providerMultipart => 'Multipart (general)';

  @override
  String get providerUrlUpload => 'URL';

  @override
  String get providerMaxUploadSize => 'Maximum upload size';

  @override
  String get providerFallbackStrategy => 'Fallback strategy';

  @override
  String get providerFallbackMethod => 'Fallback method';

  @override
  String get providerPreprocessing => 'Audio preprocessing';

  @override
  String get providerPreprocessingHelp =>
      'Reduces audio file size, but resampling can change the audio and may affect transcription accuracy.';

  @override
  String get providerPreprocessingMethod => 'Preprocessing method';

  @override
  String get providerUploadMultipartHelp =>
      'Direct multipart/form-data upload. The request body includes audio, form fields, and multipart boundaries.';

  @override
  String get providerUploadBase64Help =>
      'Sends Base64 in JSON, which can bypass some providers’ multipart-specific limits. Base64 expansion and JSON fields count toward the upload limit.';

  @override
  String get providerUploadUrlHelp =>
      'Provide a public URL for the provider to download. Supports very large files (e.g. Together AI 1 GB).';

  @override
  String get providerUploadBudgetHelp =>
      'This value triggers raw-audio fallback and limits the final request body. The app checks raw audio, encoded files, and upload size. Multipart includes form fields and boundaries; Base64 JSON includes encoding expansion and fields. The 25 MB default matches the OpenAI audio API limit.';

  @override
  String get providerFallbackTriggerHelp =>
      'Triggered when raw audio or the complete request body exceeds its limit. Specific fallback (Base64) takes priority over general fallback (compression/chunking).';

  @override
  String get providerFallbackNone => 'None (reject immediately)';

  @override
  String get providerFallbackSpecific => 'Specific fallback (Base64)';

  @override
  String get providerFallbackGeneric =>
      'General fallback (compression/chunking)';

  @override
  String get providerFallbackAll => 'Try all (recommended)';

  @override
  String get providerFallbackSpecificHelp =>
      'Try Base64 JSON. Send only if the request body, including Base64 expansion and JSON fields, fits the limit.';

  @override
  String get providerFallbackGenericHelp =>
      'If enabled, compress the full WAV first. If it still exceeds the limit and chunking is enabled, split the source PCM and encode each chunk. PCM WAV only.';

  @override
  String get providerFallbackAllHelp =>
      'Try Base64 within the request-body limit first. Then, if enabled, compress the full WAV; if it still exceeds the limit and chunking is enabled, split the source PCM and encode each chunk. PCM WAV only.';

  @override
  String get providerFallbackRejectHelp =>
      'Reject the file if it exceeds the limit; do not try a fallback.';

  @override
  String get providerPreprocessNone => 'None';

  @override
  String get providerPreprocessResample => 'WAV resampling (16 kHz mono)';

  @override
  String get providerPreprocessResampleHelp =>
      'Resamples to 16 kHz and mixes to mono; this can change the audio.';

  @override
  String get providerPreprocessNoneHelp => 'No preprocessing; send as is.';

  @override
  String get assistantDefaultsScopeHelp =>
      'Default model and tools apply only to new conversations created under this assistant. Existing conversations keep their own settings. Tool output truncation applies to all conversations.';

  @override
  String get assistantDefaultModelTitle => 'Default model';

  @override
  String get assistantDefaultModelHelp =>
      'Model used for new conversations; leave unset to let the conversation choose.';

  @override
  String get assistantNoDefault => 'Not set';

  @override
  String get assistantNoModelsAvailable =>
      'No models available. Configure an LLM provider in Settings.';

  @override
  String get assistantDefaultToolsTitle => 'Default enabled tools';

  @override
  String get assistantDisabledToolsHelp =>
      'Disabled tools will not be enabled automatically in new conversations.';

  @override
  String get assistantUnconfiguredToolsHelp =>
      'Default tools are not configured. New conversations will enable all tools automatically.';

  @override
  String get assistantEnableAll => 'Enable all';

  @override
  String get assistantDisableAll => 'Disable all';

  @override
  String get assistantNoToolsAvailable => 'No tools available';

  @override
  String get assistantTruncateToolOutput => 'Tool output truncation';

  @override
  String get assistantTruncateToolOutputHelp =>
      'Maximum characters in each tool result before it is sent to the model. Applies to all conversations under this assistant.';

  @override
  String get assistantEnableTruncation => 'Enable truncation';

  @override
  String assistantTruncatedTo(String count) {
    return 'Long results are truncated to $count characters';
  }

  @override
  String get assistantSendFullResult =>
      'Send full result (no model-input truncation)';

  @override
  String get assistantMaxCharacters => 'Maximum characters';

  @override
  String get assistantCharactersNotTokens => 'Unit: characters (not tokens)';

  @override
  String assistantDefaultCharacterCount(String count) {
    return 'Default: $count';
  }

  @override
  String assistantCharacterRange(String minimum, String maximum) {
    return 'Valid range: $minimum–$maximum characters';
  }

  @override
  String get assistantNewConversationPreview => 'New conversation preview';

  @override
  String assistantEnabledToolCount(String enabled, String total) {
    return '$enabled / $total enabled';
  }

  @override
  String get assistantAllToolsAutoEnabled =>
      'All tools are enabled automatically (not configured)';

  @override
  String get assistantMoreActions => 'More actions';

  @override
  String get assistantChooseEmoji => 'Choose emoji';

  @override
  String get assistantNameLabel => 'Assistant name';

  @override
  String get assistantDescriptionOptional => 'Description (optional)';

  @override
  String get assistantSelectionTitle => 'Choose an assistant';

  @override
  String get assistantMarketTooltip => 'Assistant marketplace';

  @override
  String get assistantDefaultPrompt =>
      'You are a helpful AI assistant. Answer the user\'s questions clearly and helpfully.';

  @override
  String get assistantCreateNew => 'Create assistant';

  @override
  String get assistantEmptyState =>
      'No assistants yet. Create one to get started.';

  @override
  String get assistantCreate => 'Create';

  @override
  String get assistantReorderHint =>
      'Long-press and drag to reorder assistants';

  @override
  String get assistantNewNameHint => 'Enter assistant name';

  @override
  String get assistantNewDescriptionHint =>
      'Briefly describe what this assistant does';

  @override
  String get assistantDeleteTitle => 'Delete assistant';

  @override
  String assistantDeleteConfirmation(String name) {
    return 'Delete assistant “$name”? This action cannot be undone.';
  }

  @override
  String get assistantEditTitle => 'Edit assistant';

  @override
  String get assistantBasicTab => 'Basic settings';

  @override
  String get assistantParametersTab => 'Parameters';

  @override
  String get assistantDefaultsTab => 'Defaults';

  @override
  String get assistantAddCustomParameter => 'Add custom parameter';

  @override
  String get assistantEditCustomParameter => 'Edit custom parameter';

  @override
  String get assistantParameterName => 'Parameter name';

  @override
  String get assistantParameterNameHint => 'e.g. top_k or provider.only';

  @override
  String get assistantParameterNameInvalid =>
      'Invalid parameter name (dot-separated segments cannot be empty)';

  @override
  String get assistantParameterType => 'Type';

  @override
  String get assistantValue => 'Value';

  @override
  String get assistantTrueFalseHint => 'true or false';

  @override
  String get assistantNumberHint => 'Enter a number';

  @override
  String assistantJsonHint(String example) {
    return 'e.g. $example';
  }

  @override
  String get assistantValueHint => 'Enter a value';

  @override
  String get assistantCancel => 'Cancel';

  @override
  String get assistantSave => 'Save';

  @override
  String get assistantParamOverrideHelp =>
      'When enabled, assistant parameters override model parameters; when disabled, model parameters are used.';

  @override
  String get assistantTemperature => 'Temperature';

  @override
  String get assistantMaxTokens => 'Maximum tokens';

  @override
  String get assistantMaxToolCalls => 'Maximum tool calls';

  @override
  String assistantRounds(String count) {
    return '$count rounds';
  }

  @override
  String get assistantUnlimited => 'Unlimited';

  @override
  String get assistantStreamOutput => 'Stream output';

  @override
  String get assistantFrequencyPenalty => 'Frequency penalty';

  @override
  String get assistantPresencePenalty => 'Presence penalty';

  @override
  String get assistantRandomSeed => 'Random seed';

  @override
  String get assistantNotSet => 'Not set';

  @override
  String get assistantSeedValue => 'Seed value';

  @override
  String get assistantIntegerSeedHint => 'Enter an integer seed';

  @override
  String get assistantWebSearch => 'Web search';

  @override
  String get assistantAddParameter => 'Add parameter';

  @override
  String get assistantNoCustomParameters => 'No custom parameters';

  @override
  String get assistantRoundsLabel => 'Rounds';

  @override
  String get modelCreateTitle => 'Add model';

  @override
  String get modelEditTitle => 'Edit model';

  @override
  String get modelDiscardTitle => 'Discard changes?';

  @override
  String get modelDiscardBody => 'You have unsaved changes. Discard them?';

  @override
  String get modelNameLabel => 'Model name';

  @override
  String get modelNameHint => 'Enter a display name (optional)';

  @override
  String get modelIdLabel => 'Model ID';

  @override
  String modelIdExample(String id) {
    return 'e.g. $id';
  }

  @override
  String get modelIdRequired => 'Model ID is required.';

  @override
  String get modelCustomParamRequired =>
      'Custom parameter name and default value are required.';

  @override
  String modelParamDuplicate(String name) {
    return 'Parameter already exists: $name';
  }

  @override
  String modelParamReserved(String name) {
    return 'Reserved OCR parameter name: $name';
  }

  @override
  String get modelParamName => 'Parameter name';

  @override
  String get modelParamDefaultValue => 'Default parameter value';

  @override
  String get modelParamDelete => 'Delete parameter';

  @override
  String modelParamJsonInvalid(String name, String value) {
    return 'Default value for parameter \"$name\" is not valid JSON: $value';
  }

  @override
  String get modelAddParameter => 'Add parameter';

  @override
  String get modelNoCustomParams => 'No custom parameters';

  @override
  String get modelBasicSettings => 'Basic settings';

  @override
  String get modelDiscardCancel => 'Cancel';

  @override
  String get modelSave => 'Save';

  @override
  String get modelUnsavedMaxTokens =>
      'Maximum output tokens is enabled but has no value.';

  @override
  String get modelMaxTokensPositive =>
      'Maximum output tokens must be a positive integer.';

  @override
  String get modelSeedInteger => 'Random seed must be an integer.';

  @override
  String get modelContextLengthRequired => 'Context length is required.';

  @override
  String get modelContextLengthPositive =>
      'Context length must be a positive integer.';

  @override
  String get modelAsrLanguageCode => 'Language code (Language)';

  @override
  String get modelAsrLanguageHint => 'e.g. zh, en, ja';

  @override
  String get modelAsrLanguageHelp =>
      'ISO-639-1 language code; leave empty for automatic detection.';

  @override
  String get modelTemperature => 'Temperature';

  @override
  String get modelTemperatureHelp =>
      'Controls output randomness; a lower value is recommended.';

  @override
  String get modelAsrPrompt => 'Prompt';

  @override
  String get modelAsrPromptHint => 'Enter a context prompt (optional)';

  @override
  String get modelAsrPromptHelp =>
      'Provide context to improve transcription accuracy, such as a list of specialist terms.';

  @override
  String get modelAsrParams => 'ASR parameters';

  @override
  String get modelEnabledParamsHelp =>
      'Enabled parameters are sent as defaults in API requests.';

  @override
  String get modelAsrResponseFormat => 'Response format';

  @override
  String get modelAsrResponseHelp => 'Format of the returned transcription.';

  @override
  String get modelAsrTimestampGranularity => 'Timestamp granularity';

  @override
  String get modelAsrVerboseHelp =>
      'Available only when response_format is verbose_json.';

  @override
  String get modelNoTrim => 'No trimming';

  @override
  String get modelAudioTrimTitle => 'Audio trimming';

  @override
  String get modelAudioTrimHelp => 'Choose how to trim the audio.';

  @override
  String get modelDeleteTrimPreset => 'Delete trim preset';

  @override
  String modelDeleteTrimConfirmation(String name) {
    return 'Delete trim preset \"$name\"?';
  }

  @override
  String get modelAddTrimPreset => 'Add custom trim';

  @override
  String get modelPlayTestAudio => 'Play test audio';

  @override
  String get modelPlayingTestAudio => 'Playing...';

  @override
  String get modelParamExists => 'Parameter already exists';

  @override
  String get asrModelIdExample => 'e.g. whisper-1';

  @override
  String get asrPromptLabel => 'Prompt';

  @override
  String get asrResponseFormatJson => 'json – JSON';

  @override
  String get asrResponseFormatText => 'text – Plain text';

  @override
  String get asrResponseFormatSrt => 'srt – Subtitles';

  @override
  String get asrResponseFormatVtt => 'vtt – Subtitles';

  @override
  String get asrResponseFormatVerbose =>
      'verbose_json – Detailed JSON (includes timestamps)';

  @override
  String get asrVerboseTimestampHelp =>
      'Selecting verbose_json enables the timestamp granularity option below.';

  @override
  String get asrTimestampSegment => 'segment – Segment level';

  @override
  String get asrTimestampWord => 'word – Word level';

  @override
  String get asrWordTimestampHelp =>
      'Word-level timestamps may be less accurate than segment-level timestamps.';

  @override
  String get reasoningAddOptionValue => 'Add option value';

  @override
  String get reasoningEditOptionValue => 'Edit option value';

  @override
  String get reasoningOptionExample => 'e.g. low, medium, high';

  @override
  String get reasoningOptionSelectionHelp =>
      'Tap a chip to select or clear it. Selected values are sent; drag to reorder. Provider values cannot be deleted, but can be hidden by clearing them.';

  @override
  String get reasoningAddOption => 'Add option';

  @override
  String get reasoningCurrentProvider => 'Current: provider';

  @override
  String get reasoningCurrentModel => 'Current: model custom';

  @override
  String get reasoningAddEffortValue => 'Add reasoning effort value';

  @override
  String get reasoningEffortExample => 'e.g. max, ultra, deep';

  @override
  String get reasoningAddToggle => 'Add reasoning toggle';

  @override
  String get reasoningToggle => 'Reasoning toggle';

  @override
  String get reasoningResetParameter => 'Reset this parameter';

  @override
  String get reasoningDisableToggle => 'Disable reasoning toggle';

  @override
  String get reasoningEnableToggle => 'Enable reasoning toggle';

  @override
  String reasoningParameterNameSource(String source) {
    return 'Parameter name ($source)';
  }

  @override
  String get reasoningNameExample => 'e.g. thinking.type, reasoning';

  @override
  String get reasoningBooleanHelp =>
      'Boolean parameters need no value; the chat panel provides an on/off switch.';

  @override
  String get reasoningOnValue => 'Value when enabled';

  @override
  String get reasoningOnExample => 'e.g. enabled, true';

  @override
  String get reasoningOffValue => 'Value when disabled';

  @override
  String get reasoningOffExample => 'e.g. disabled, false';

  @override
  String reasoningToggleValuesHelp(String onValue, String offValue) {
    return 'When enabled, sends “$onValue”; when disabled, sends “$offValue”.';
  }

  @override
  String get reasoningAddEffort => 'Add reasoning effort';

  @override
  String get reasoningFillToggleFirst => 'Complete the reasoning toggle first';

  @override
  String get reasoningFillToggleBeforeEffort =>
      'Complete the reasoning toggle before configuring reasoning effort.';

  @override
  String get reasoningAddValue => 'Add value';

  @override
  String get reasoningJsonValue => 'JSON value';

  @override
  String reasoningJsonExample(String example) {
    return 'e.g. $example';
  }

  @override
  String get reasoningSelectedChipHelp =>
      'Tap a chip to select or clear it. Selected values appear in the chat reasoning panel; drag to reorder. Provider values cannot be deleted, but can be hidden.';

  @override
  String get reasoningAddParameter => 'Add reasoning parameter';

  @override
  String get reasoningToggleIncomplete =>
      'Complete the reasoning toggle before configuring reasoning effort.';

  @override
  String get llmContextLength => 'Context length';

  @override
  String get llmContextHint => 'Enter context length';

  @override
  String get llmContextHelp =>
      'Maximum context window size for the model (tokens).';

  @override
  String get llmReasoningParams => 'Reasoning parameters';

  @override
  String get llmReasoningHelp =>
      'Configure reasoning parameters for chat. The reasoning toggle controls its parameter name and on/off values. Add reasoning effort values, reorder them, and select which values appear in the chat panel. Provider values are synchronized when this page opens. These settings control model parameter availability; the chat panel toggle is managed separately.';

  @override
  String get llmAddReasoningParam => 'Add reasoning parameter';

  @override
  String get llmCustomEndpointType => 'Custom endpoint type';

  @override
  String get llmInheritEndpointType =>
      'When disabled, use the endpoint type from provider settings.';

  @override
  String get llmEndpointType => 'Endpoint type';

  @override
  String get llmEndpointOpenAi => 'OpenAI compatible (Chat Completions)';

  @override
  String get llmEndpointAnthropic => 'Anthropic format (Messages API)';

  @override
  String get llmEndpointHelp =>
      'The endpoint type must match the provider API URL. Changing it affects the format used for new conversations with this model.';

  @override
  String get llmTopPHelp =>
      'Nucleus sampling parameter; controls cumulative probability for word selection.';

  @override
  String get llmFrequencyPenaltyLabel => 'Frequency penalty';

  @override
  String get llmFrequencyPenaltyHelp =>
      'Reduces repetition; negative values increase it.';

  @override
  String get llmPresencePenaltyLabel => 'Presence penalty';

  @override
  String get llmPresencePenaltyHelp =>
      'Encourages new topics; negative values encourage repetition.';

  @override
  String get llmMaxTokensHint => 'Optional, e.g. 4096';

  @override
  String get llmTokensPerResponse => 'Maximum tokens generated per response.';

  @override
  String get llmSeedLabel => 'Random seed (Seed)';

  @override
  String get llmSeedHint => 'Optional, e.g. 42';

  @override
  String get llmSeedHelp => 'Setting this makes output reproducible.';

  @override
  String get llmInheritedCustomHelp =>
      'Provider custom parameters are shown here and synchronized whenever this page opens.';

  @override
  String get llmBooleanParamHelp => 'Boolean parameters do not need a value.';

  @override
  String get modelContextReq => 'Context length is required.';

  @override
  String get modelContextPositive =>
      'Context length must be a positive integer.';

  @override
  String modelParamNameInvalid(String name) {
    return 'Invalid parameter name (dot-separated segments cannot be empty): $name';
  }

  @override
  String modelParamFinite(String name, String valueLabel, String value) {
    return 'Parameter \"$name\" $valueLabel must be a finite number: $value';
  }

  @override
  String get modelReasoningIncomplete =>
      'Complete the reasoning toggle before enabling other reasoning parameters.';

  @override
  String get modelReasoningOptionsRequired =>
      'Add at least one option value to the reasoning parameter.';

  @override
  String modelReasoningError(String error) {
    return 'Reasoning parameter error: $error';
  }

  @override
  String modelReasoningDuplicate(String name) {
    return 'Duplicate reasoning parameter: $name';
  }

  @override
  String modelReasoningCustomDuplicate(String name) {
    return 'Reasoning and custom parameters share the name: $name';
  }

  @override
  String get modelSeedRequired => 'Random seed is enabled but empty.';

  @override
  String get ocrParamsTitle => 'OCR parameters';

  @override
  String get ocrParamsHelp =>
      'Uses the OpenAI-compatible vision Chat Completions format. Parameters below are optional; unset or disabled parameters are not sent. Add provider-specific parameters below if supported by its API.';

  @override
  String get ocrRequestSizeOverride => 'Request JSON size override';

  @override
  String get ocrInheritProvider => 'Leave empty to inherit provider settings';

  @override
  String get ocrBudgetDefault =>
      'When empty, inherits provider settings; if the provider has no value, the default is 20 MiB.';

  @override
  String ocrBudgetValue(String size) {
    return 'When empty, inherits provider settings ($size MiB); if the provider has no value, the default is 20 MiB.';
  }

  @override
  String audioTrimDirection(String direction, String seconds) {
    return 'Trim $direction ${seconds}s';
  }

  @override
  String audioTrimBeginning(String seconds) {
    return 'Trim the first ${seconds}s';
  }

  @override
  String get audioTrimNone => 'Do not trim audio';

  @override
  String get trimNameLabel => 'Trim method name *';

  @override
  String get trimNameHint => 'e.g. silence trimming';

  @override
  String get trimDurationLabel => 'Trim duration (seconds) *';

  @override
  String get trimDurationHint => 'e.g. 0.123';

  @override
  String get trimNameAndDurationRequired => 'Name and duration are required.';

  @override
  String get trimDurationInvalid => 'Enter a valid positive duration.';

  @override
  String get testAudioHostMissing => 'Host is not configured.';

  @override
  String get testAudioKeyMissing => 'Key is not configured.';

  @override
  String testAudioContentTypeError(String contentType) {
    return 'Response Content-Type is $contentType, not audio.';
  }

  @override
  String get testAudioEmpty => 'The server returned empty audio data.';

  @override
  String testAudioTimeoutConnection(String details) {
    return 'Connection timed out. Check your network. $details';
  }

  @override
  String testAudioTimeoutReceive(String details) {
    return 'Receive timed out; the server responded too slowly. $details';
  }

  @override
  String testAudioRequestCancelled(String details) {
    return 'Request cancelled. $details';
  }

  @override
  String testAudioNetworkError(String message) {
    return 'Network error: $message';
  }

  @override
  String get testAudioNoBody => 'No response body';

  @override
  String testAudioCorsHelp(String details) {
    return 'Unable to connect to server. On web, this may be caused by CORS or an incorrect API URL. Check the provider API URL and whether the server allows cross-origin requests. $details';
  }

  @override
  String get trimModelNameHint =>
      'A friendly name for display and identification, e.g. \"GPT-4o Mini TTS\". Use different names to distinguish models from the same provider.';

  @override
  String get trimModelIdHelp =>
      'Unique identifier used in API calls, e.g. \"gpt-4o-mini-tts\". It must match the model ID provided by the vendor.';

  @override
  String get ttsVoiceRangeTitle => 'Volume range';

  @override
  String get ttsMinVolume => 'Minimum volume';

  @override
  String get ttsMaxVolume => 'Maximum volume';

  @override
  String get ttsSpeedRangeTitle => 'Speed range';

  @override
  String get ttsMinSpeed => 'Minimum speed';

  @override
  String get ttsMaxSpeed => 'Maximum speed';

  @override
  String get ttsMaxAudioLength => 'Maximum audio length per request *';

  @override
  String get ttsAudioLengthHint => 'e.g. 1000';

  @override
  String get ttsNoVoices => 'No voices. Tap to edit.';

  @override
  String get ttsInstructionSupported =>
      'Model supports the instruction parameter';

  @override
  String get ttsInstructionHelp =>
      'When enabled, TTS requests can include instructions for tone, emotion, speaking speed, and more.';

  @override
  String get ttsStreamSupported => 'Model supports streaming output';

  @override
  String get ttsStreamHelp =>
      'Enables this model for streaming scenarios. Confirm the model supports streaming before enabling.';

  @override
  String modelParamBooleanExpected(String name, String value) {
    return 'Parameter “$name” must be true or false: $value';
  }

  @override
  String get ttsMaxAudioLengthRequired =>
      'Maximum audio length per request is required; enter a positive integer.';

  @override
  String get asrLanguageExample => 'e.g. zh, en, ja';

  @override
  String get llmReasoningFullHelp =>
      'The reasoning toggle controls whether reasoning is sent and lets you define the parameter name and on/off values. There is one reasoning-effort parameter. Select values and drag to reorder them; selected values appear in the chat reasoning panel. Add other reasoning parameters below. Parameter names support dot notation such as thinking.type, which becomes a nested JSON object. Provider reasoning parameters synchronize when this page opens. The switches here control model parameters; the chat reasoning toggle is separate.';

  @override
  String get llmTemperatureHelp =>
      'Controls output randomness; higher values are more creative.';

  @override
  String get llmBooleanValueHelp => 'Boolean parameters do not need a value.';

  @override
  String get reasoningDisableEffort => 'Disable reasoning effort';

  @override
  String get reasoningEnableEffort => 'Enable reasoning effort';

  @override
  String get ocrJsonSizePositive =>
      'Request JSON size must be a positive MiB value.';

  @override
  String get ttsRangeInvalid =>
      'Enter numeric minimum and maximum values for each range; the minimum must not exceed the maximum.';

  @override
  String ttsRangePair(String kind) {
    return 'Enter both the minimum and maximum $kind, or leave both empty.';
  }

  @override
  String get ttsEditTrimTitle => 'Edit custom trim';

  @override
  String ttsVoicesCount(String count) {
    return 'Voices ($count)';
  }

  @override
  String ttsRequestFormatExample(String syntax) {
    return 'Generated in the request format: $syntax';
  }

  @override
  String get mcpServerNameRequired => 'Please enter an MCP server name.';

  @override
  String get mcpStdioCommandRequired => 'stdio mode requires a command.';

  @override
  String get mcpSseUrlRequired => 'SSE mode requires a URL.';

  @override
  String get mcpEditServerTitle => 'Edit MCP server';

  @override
  String get mcpCreateServerTitle => 'New MCP server';

  @override
  String get mcpUnsavedChangesTitle => 'Unsaved changes';

  @override
  String get mcpUnsavedChangesConfirm =>
      'You have unsaved changes. Discard them?';

  @override
  String get mcpTransportType => 'Transport type';

  @override
  String get mcpServerName => 'Server name';

  @override
  String get mcpServerNameHint => 'Enter an MCP server name';

  @override
  String get mcpCommand => 'Command';

  @override
  String get mcpCommandExample => 'Example: npx';

  @override
  String get mcpArguments => 'Arguments';

  @override
  String get mcpArgumentsHint =>
      'Separate arguments with commas, for example: -y, @modelcontextprotocol/server-filesystem, /tmp';

  @override
  String get mcpSseUrlExample => 'Example: http://localhost:3001/sse';

  @override
  String get mcpApiKey => 'API key';

  @override
  String get mcpApiKeyHint => 'Enter an API key (optional)';

  @override
  String get mcpShowKey => 'Show key';

  @override
  String get mcpHideKey => 'Hide key';

  @override
  String get mcpDescriptionHint =>
      'Enter a description for this MCP server (optional)';

  @override
  String get mcpStdioDescription =>
      'stdio starts a local child process as an MCP server and communicates through standard input/output. Recommended for local tools.';

  @override
  String get mcpSseDescription =>
      'SSE connects to a remote MCP server over HTTP SSE. Recommended for remote services.';

  @override
  String get mcpLocalStdio => 'Local (stdio)';

  @override
  String get mcpRemoteSse => 'Remote (SSE)';

  @override
  String get mcpSaving => 'Saving…';

  @override
  String get providerTestSafetyNote =>
      'This test sends a real request to the selected service. MCP only calls the read-only tools/list method; HTTP and web search run one query. Todo reads the list by default; to protect current data, omit the todos parameter or set it to null.';

  @override
  String get providerDeleteConfigTitle => 'Delete configuration';

  @override
  String get providerDeleteConfigConfirm =>
      'Delete this provider configuration and all of its models?';

  @override
  String get providerCreateGroup => 'New group';

  @override
  String get providerEditGroup => 'Edit group';

  @override
  String get providerGroupName => 'Group name';

  @override
  String get providerGroupNameExists =>
      'A group with this name already exists.';

  @override
  String get providerDeleteGroup => 'Delete group';

  @override
  String providerDeleteGroupConfirm(String groupName) {
    return 'Deleting “$groupName” will move its configurations to “Other MCP services”.';
  }

  @override
  String get providerMoveToGroup => 'Move to group';

  @override
  String get providerUnnamed => '(Unnamed)';

  @override
  String get providerHttpSearch => 'HTTP search';

  @override
  String providerHttpToolSubtitle(String url) {
    return 'HTTP tool: $url';
  }

  @override
  String providerLocalStdioSubtitle(String command) {
    return 'Local (stdio): $command';
  }

  @override
  String providerRemoteSseSubtitle(String url) {
    return 'Remote (SSE): $url';
  }

  @override
  String get providerServices => 'Service configurations';

  @override
  String get providerServicesDescription =>
      'Manage remote connections, local stdio, and HTTP search by group';

  @override
  String get providerCreateGroupAction => 'New group';

  @override
  String get providerGroupEmpty =>
      'This group has no configurations. Select “Add” to add an item.';

  @override
  String get providerBuiltinTools => 'Built-in tools';

  @override
  String get providerBuiltinToolsDescription =>
      'Stroom-provided local tool interfaces. Web search is listed in its service group.';

  @override
  String get providerBuiltinToolInterface => 'Built-in tool interface';

  @override
  String get providerViewInterface => 'View interface';

  @override
  String get providerConfigTitle => 'Configuration';

  @override
  String get providerNotFound => 'Provider not found';

  @override
  String get providerConfigurationHeading => 'Provider configuration';

  @override
  String get providerBuiltinWebSearchEmpty =>
      'Built-in web search supports Google, Bing, and Baidu. Its model tool name is web_search.';

  @override
  String get providerNoConfigsAdd =>
      'No provider configurations yet. Select “Add” to create one.';

  @override
  String get providerNoHost => '(Host not set)';

  @override
  String get providerServicesAndTools => 'Services and tools';

  @override
  String get providerManageServicesDescription =>
      'Manage MCP servers, HTTP search, and Stroom built-in tools.';

  @override
  String get providerNoServices => 'No service configurations yet';

  @override
  String get providerAddServiceDescription =>
      'Add an MCP service or HTTP search interface to use it in assistants.';

  @override
  String get providerAddService => 'Add service';

  @override
  String get providerBuiltinBadge => 'Built-in';

  @override
  String get providerBuiltinTtsName => 'TTS (Text to Speech)';

  @override
  String get providerBuiltinLlmName => 'LLM (Large Language Model)';

  @override
  String get providerBuiltinOcrName => 'OCR (Optical Character Recognition)';

  @override
  String get providerBuiltinAsrName => 'STT (Speech to Text)';

  @override
  String get providerBuiltinMcpName => 'MCP (Model Context Protocol)';

  @override
  String get providerBuiltinSearchGroupName => 'Search';

  @override
  String get providerBuiltinMcpServicesGroupName => 'Other MCP Services';

  @override
  String get providerConnectivityTest => 'Connectivity test';

  @override
  String get providerMoveGroupTooltip => 'Move to group';

  @override
  String get providerDeleteTooltip => 'Delete configuration';

  @override
  String providerGroupItemCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '# items',
      one: '# item',
      zero: 'No items',
    );
    return '$_temp0';
  }

  @override
  String get providerGroupActions => 'Group actions';

  @override
  String get providerEditGroupAction => 'Edit group';

  @override
  String get providerDeleteGroupAction => 'Delete group';

  @override
  String get providerAddItem => 'Add item';

  @override
  String get providerMcpMasterLabel => 'MCP servers';

  @override
  String get providerMcpMasterDescription =>
      'Controls whether MCP servers and built-in search tools are available in assistants and chats.';

  @override
  String get providerEnabled => 'Enabled';

  @override
  String get providerDisabled => 'Disabled';

  @override
  String get providerEditSettings => 'Edit provider settings';

  @override
  String get providerModelList => 'Models';

  @override
  String get providerNoModels => 'No models yet';

  @override
  String get providerDeleteModel => 'Delete model';

  @override
  String get providerDeleteModelConfirm =>
      'Are you sure you want to delete this model?';

  @override
  String get providerEditConfig => 'Edit configuration';

  @override
  String providerCreateNamedConfig(String entryName) {
    return 'New $entryName configuration';
  }

  @override
  String get toolHttpSearchType => 'Connection type: HTTP search';

  @override
  String toolInterface(String name) {
    return 'Tool interface: $name';
  }

  @override
  String get toolParameterDefinitions => 'Parameter definitions';

  @override
  String get toolHttpAddress => 'HTTP endpoint URL';

  @override
  String get toolInvalidHttpUrl => 'Enter a valid HTTP or HTTPS URL.';

  @override
  String get toolBuiltinType => 'Connection type: Stroom built-in tool';

  @override
  String get toolBuiltinEnableHelp =>
      'Enable this tool for an assistant in that assistant’s default tool settings.';

  @override
  String get mcpSseUrlLabel => 'SSE URL';

  @override
  String get mcpUrlLabel => 'URL';

  @override
  String providerModelId(String modelId) {
    return 'Model ID: $modelId';
  }

  @override
  String get providerValueNotSet => '(Not set)';

  @override
  String get providerApiKeyInputHint => 'Enter an API key';

  @override
  String get providerSettingsTitle => 'Provider configuration';

  @override
  String get providerBasicInfoTab => 'Basic information';

  @override
  String get providerParameterSettingsTab => 'Parameter settings';

  @override
  String get providerOptionValuesReorderHelp =>
      'Option values (hold the handle to drag and reorder)';

  @override
  String providerOptionIndexLabel(String index) {
    return 'Option $index';
  }

  @override
  String providerOptionExampleHint(String example) {
    return 'e.g. $example';
  }

  @override
  String get providerDeleteOptionTooltip => 'Delete option';

  @override
  String get providerAddOption => 'Add option';

  @override
  String get providerAddCustomParam => 'Add parameter';

  @override
  String get providerNoCustomParams => 'No custom parameters yet';

  @override
  String get providerParamNameLabel => 'Parameter name';

  @override
  String get providerParamDefaultValueLabel => 'Default parameter value';

  @override
  String get providerBooleanParamNoValue =>
      'Boolean parameters do not need a value. The chat panel provides an on/off toggle.';

  @override
  String get providerReasoningParamsHeading => 'Reasoning parameters';

  @override
  String providerReasoningSettingsHelp(
    String parameterName,
    String jsonExample,
  ) {
    return 'The reasoning toggle turns reasoning on or off in chat; you choose its parameter name and on/off values. You can configure one reasoning effort parameter with a required name and optional choices. If you enter only a name, the model configuration can provide the values. Use the buttons below to add other reasoning parameters. Parameter names support dot nesting, for example $parameterName expands to $jsonExample.';
  }

  @override
  String get providerAddReasoningParam => 'Add reasoning parameter';

  @override
  String get providerAddReasoningToggle => 'Add reasoning toggle';

  @override
  String get providerReasoningToggle => 'Reasoning toggle';

  @override
  String get providerDeleteReasoningToggle => 'Delete reasoning toggle';

  @override
  String providerParamNameHint(String examples) {
    return 'e.g. $examples';
  }

  @override
  String get providerReasoningBooleanHelp =>
      'Boolean parameters do not need a value. The chat panel provides an on/off toggle.';

  @override
  String get providerToggleOnValueLabel => 'On value';

  @override
  String get providerToggleOffValueLabel => 'Off value';

  @override
  String providerReasoningToggleSummary(String onValue, String offValue) {
    return 'When reasoning is on, send “$onValue”; when it is off, send “$offValue”.';
  }

  @override
  String get providerAddReasoningEffort => 'Add reasoning effort';

  @override
  String get providerDeleteReasoningEffort =>
      'Delete reasoning effort parameter';

  @override
  String get providerReasoningEffortLockedHint =>
      'Complete the reasoning toggle before configuring reasoning effort.';

  @override
  String get providerJsonValueLabel => 'JSON value';

  @override
  String get providerReasoningOptionsHelp =>
      'Option values (optional; if only the parameter name is entered, the model configuration supplies the value). Hold the handle to drag and reorder.';

  @override
  String get providerParamNameNestedLabel =>
      'Parameter name (supports dot nesting)';

  @override
  String get providerToggleEffortPrerequisite =>
      'Complete the reasoning toggle before configuring reasoning effort.';

  @override
  String get providerToggleRequiredHint =>
      'Complete the reasoning toggle first.';

  @override
  String get providerDeleteCustomParam => 'Delete parameter';

  @override
  String get modelSaveSuccess => 'Model saved';

  @override
  String get modelSaving => 'Saving…';

  @override
  String modelOriginalError(String error) {
    return 'Original error: $error';
  }

  @override
  String get paramTypeStringLabel => 'String';

  @override
  String get paramTypeNumberLabel => 'Number';

  @override
  String get paramTypeBooleanLabel => 'Boolean';

  @override
  String get paramTypeJsonLabel => 'JSON';

  @override
  String ocrConfigUnsupportedParamType(String type) {
    return 'Unsupported type: $type';
  }

  @override
  String ocrConfigUnsupportedParamSaveError(String name, String type) {
    return 'Parameter “$name” uses unsupported type “$type”. Replace it with a supported type or remove the parameter before saving.';
  }

  @override
  String get paramTypeStringHint => 'e.g. cheerful';

  @override
  String get paramTypeNumberHint => 'e.g. 0.8';

  @override
  String get paramTypeBooleanHint => 'e.g. true';

  @override
  String get paramTypeJsonHint => 'e.g. ';

  @override
  String get ankiPageTitle => 'Anki flashcards';

  @override
  String get ankiStatsTooltip => 'Study statistics';

  @override
  String get ankiBrowseCardsTooltip => 'Browse cards';

  @override
  String get ankiStatsTotalCards => 'Total cards';

  @override
  String get ankiStatsNewCards => 'New cards';

  @override
  String get ankiStatsLearning => 'Learning';

  @override
  String get ankiStatsDueForReview => 'Due for review';

  @override
  String get ankiStatsReviewHistory => 'Review history';

  @override
  String get ankiStatsLearningProgress => 'Study progress';

  @override
  String get ankiStatsReviewRate => 'Review rate';

  @override
  String get ankiBrowserSearchHint => 'Search cards...';

  @override
  String get ankiBrowserEmpty => 'No cards';

  @override
  String ankiCardBrowserLoadError(String error) {
    return 'Failed to load cards: $error';
  }

  @override
  String get ankiSyncTooltip => 'AnkiWeb sync';

  @override
  String get ankiNewDeckTooltip => 'New deck';

  @override
  String ankiDeckLoadError(String error) {
    return 'Failed to load decks: $error';
  }

  @override
  String get ankiEmptyDecksTitle => 'No decks yet';

  @override
  String get ankiEmptyDecksDescription => 'Create a deck to start studying';

  @override
  String get ankiNewDeckTitle => 'New deck';

  @override
  String get ankiDeckNameHint => 'Deck name';

  @override
  String get ankiCreateDeck => 'Create';

  @override
  String get ankiRenameDeck => 'Rename deck';

  @override
  String get ankiConfirm => 'OK';

  @override
  String get ankiDeleteDeckTitle => 'Delete deck';

  @override
  String ankiDeleteDeckConfirmation(String deckName) {
    return 'Delete “$deckName” and all its cards?';
  }

  @override
  String get ankiAddCardTitle => 'Add card';

  @override
  String get ankiNoteTypeLabel => 'Note type';

  @override
  String ankiClozeTextHint(String clozeSyntax) {
    return 'Text (mark deletions with $clozeSyntax)';
  }

  @override
  String get ankiFrontQuestionHint => 'Front (question)';

  @override
  String get ankiBackExtraLabel => 'Back / extra';

  @override
  String get ankiTagsLabel => 'Tags (separated by spaces)';

  @override
  String get ankiTagsHint => 'Example: math physics';

  @override
  String get ankiAdd => 'Add';

  @override
  String get ankiStatNew => 'New';

  @override
  String get ankiStatLearning => 'Learning';

  @override
  String get ankiStatReview => 'Review';

  @override
  String get ankiAddCardAction => 'Add card';

  @override
  String get ankiRenameAction => 'Rename';

  @override
  String get ankiDeleteAction => 'Delete';

  @override
  String get ankiNoCardContent => 'No card content';

  @override
  String get ankiStudy => 'Study';

  @override
  String get ankiWhiteboardTooltip => 'Whiteboard';

  @override
  String get ankiFrontLabel => 'Front';

  @override
  String get ankiBackLabel => 'Back';

  @override
  String get ankiShowAnswer => 'Show answer';

  @override
  String get ankiRatingAgain => 'Again';

  @override
  String get ankiRatingHard => 'Hard';

  @override
  String get ankiRatingGood => 'Good';

  @override
  String get ankiRatingEasy => 'Easy';

  @override
  String get ankiNoCardsToStudy => 'No cards to study right now';

  @override
  String get ankiNoCardsHint => 'Add new cards or come back later';

  @override
  String get ankiBack => 'Back';

  @override
  String get ankiSyncPageTitle => 'Anki sync';

  @override
  String get ankiSyncChooseMode => 'Choose a sync mode';

  @override
  String get ankiSyncModeHelp =>
      'Login status is stored separately for each service. Switching modes does not merge or overwrite data.';

  @override
  String get ankiSyncSelfHostedMode => 'Self-hosted server';

  @override
  String get ankiSyncServerAddress => 'Server address';

  @override
  String get ankiSyncServerHelp =>
      'Remote self-hosted servers must use HTTPS; HTTP is allowed for local addresses. The server must support Anki sync v10, and certificate verification is enabled by default.';

  @override
  String get ankiSyncCustomCaTitle => 'Custom CA certificate (optional)';

  @override
  String get ankiSyncCustomCaHelp =>
      'Only enter this when the server uses a self-signed certificate';

  @override
  String get ankiSyncOfficialHelp =>
      'Use the official AnkiWeb sync service. Your password is sent only when logging in and is not stored in Stroom.';

  @override
  String ankiSyncConnected(String service) {
    return 'Connected to $service';
  }

  @override
  String ankiSyncNotConnected(String service) {
    return 'Not connected to $service';
  }

  @override
  String ankiSyncLoginForService(String service) {
    return 'Log in to $service';
  }

  @override
  String get ankiSyncCheckServerStatus => 'Check server status';

  @override
  String get ankiSyncLogout => 'Log out';

  @override
  String get ankiSyncBothWays => 'Two-way sync';

  @override
  String get ankiSyncOverwriteServer => 'Replace server data with local data';

  @override
  String get ankiSyncReplaceLocal => 'Replace local data with server data';

  @override
  String get ankiSyncHelp =>
      'Two-way sync merges incremental collection changes and transfers media files. If the schema version differs, choose a full upload or download. A failed full download will try to restore the original collection and media directory.';

  @override
  String get ankiSyncStatusRestored =>
      'Restored the securely saved login session';

  @override
  String get ankiSyncStatusReadSavedSessionFailed =>
      'Could not read the saved login session. Please log in again.';

  @override
  String get ankiSyncInvalidServerUrl =>
      'Server address must be an HTTPS URL. HTTP is allowed only for a local loopback address. User information and query parameters are not allowed.';

  @override
  String ankiSyncStatusSettingsNotSaved(String error) {
    return 'Settings not saved: $error';
  }

  @override
  String get ankiSyncStatusServerAddressChanged =>
      'Server address changed. Please log in again to continue.';

  @override
  String get ankiSyncStatusVerifyingLogin => 'Verifying login…';

  @override
  String get ankiSyncStatusLoginSuccess =>
      'Login successful. Your password was not saved; the sync key was encrypted and saved.';

  @override
  String get ankiSyncLoginSuccessPromptTitle => 'Login successful';

  @override
  String get ankiSyncLoginSuccessPromptMessage =>
      'Would you like to sync your collection now?';

  @override
  String get ankiSyncLoginSuccessPromptSync => 'Sync now';

  @override
  String get ankiSyncLoginSuccessPromptLater => 'Continue';

  @override
  String get ankiSyncStatusLoginSuccessNoSave =>
      'Login successful, but the sync key could not be stored securely. You will need to log in again after closing this page.';

  @override
  String ankiSyncStatusLoginFailed(String error) {
    return 'Login failed: $error';
  }

  @override
  String get ankiSyncLoginAnkiWeb => 'Log in to AnkiWeb';

  @override
  String get ankiSyncLoginSelfHosted => 'Log in to self-hosted server';

  @override
  String get ankiSyncEmailOrUsername => 'Email / username';

  @override
  String get ankiSyncEmailOrUsernameRequired => 'Enter an email or username';

  @override
  String get ankiSyncPassword => 'Password';

  @override
  String get ankiSyncPasswordRequired => 'Enter a password';

  @override
  String get ankiSyncLogin => 'Log in';

  @override
  String get ankiSyncStatusPreparingServerSettings =>
      'Preparing server settings…';

  @override
  String get ankiSyncStatusReadingCollection =>
      'Reading server collection status…';

  @override
  String get ankiSyncStatusConnectedCollectionEmpty =>
      'Connected. The server collection is empty.';

  @override
  String get ankiSyncStatusConnectedStatusRead =>
      'Connected. Server status was read.';

  @override
  String get ankiSyncStatusUpgradeClient =>
      'This server requires a newer sync client.';

  @override
  String ankiSyncStatusCheckFailed(String error) {
    return 'Status check failed: $error';
  }

  @override
  String get ankiSyncStatusPreparingUpload => 'Preparing upload settings…';

  @override
  String get ankiSyncOverwriteServerConfirmTitle =>
      'Replace the server collection with the local one?';

  @override
  String get ankiSyncOverwriteServerConfirmMessage =>
      'The server collection will be fully replaced with local data. Stroom will first keep a backup of the local database.\n\nMedia files will still be synchronized in both directions according to the server media list.';

  @override
  String get ankiSyncOverwriteServerAction => 'Replace server collection';

  @override
  String get ankiSyncStatusBackingUpUploading =>
      'Backing up and uploading collection…';

  @override
  String ankiSyncStatusUploadComplete(
    int uploaded,
    int downloaded,
    int deleted,
    String backup,
  ) {
    return 'The server accepted the local collection. Media sync completed: uploaded $uploaded files, downloaded $downloaded, deleted $deleted.$backup Please check server status again.';
  }

  @override
  String ankiSyncStatusBackupPath(String path) {
    return '\nLocal backup: $path';
  }

  @override
  String get ankiSyncStatusMediaSyncIncomplete =>
      'The server collection was replaced, but media sync did not finish: ';

  @override
  String get ankiSyncStatusUploadFailed => 'Upload failed: ';

  @override
  String get ankiSyncStatusPreparingDownload => 'Preparing download settings…';

  @override
  String get ankiSyncReplaceLocalConfirmTitle =>
      'Replace the local collection with the server one?';

  @override
  String get ankiSyncReplaceLocalConfirmMessage =>
      'The local collection will be replaced with server data. Stroom will first keep a backup of the local database.\n\nServer media will replace local media and missing files will be downloaded. If any step fails or the app exits in the middle, Stroom will restore the local collection and media before opening the decks next time.';

  @override
  String get ankiSyncReplaceLocalAction => 'Replace local data';

  @override
  String get ankiSyncStatusDownloadingValidating =>
      'Downloading and validating collection…';

  @override
  String ankiSyncStatusDownloadComplete(
    int downloaded,
    int uploaded,
    int deleted,
    String backup,
  ) {
    return 'The local collection was replaced and passed the SQLite check. Media sync completed: downloaded $downloaded files, uploaded $uploaded, deleted $deleted.$backup Please check server status again.';
  }

  @override
  String ankiSyncStatusDownloadFailed(String error) {
    return 'Download failed: $error';
  }

  @override
  String get ankiSyncStatusPreparingSync => 'Preparing sync…';

  @override
  String get ankiSyncStatusMergingChanges => 'Merging collection changes…';

  @override
  String get ankiSyncStatusMergeCompleteSyncMedia =>
      'Collection changes merged. Syncing media files…';

  @override
  String ankiSyncStatusChangedNotes(int notes, int cards, int reviews) {
    return '$notes notes, $cards cards, and $reviews review records added or updated';
  }

  @override
  String get ankiSyncStatusNoCollectionChanges =>
      'No collection changes to merge';

  @override
  String ankiSyncStatusTwoWayComplete(
    String collection,
    int uploaded,
    int downloaded,
    int deleted,
  ) {
    return 'Two-way sync complete: $collection; media uploaded $uploaded, downloaded $downloaded, deleted $deleted.';
  }

  @override
  String get ankiSyncStatusCollectionMergedMediaIncomplete =>
      'Collection changes were merged, but media sync did not finish: ';

  @override
  String get ankiSyncStatusSyncIncomplete => 'Sync did not finish: ';

  @override
  String get ankiSyncStatusClearingLogin => 'Clearing login session…';

  @override
  String get ankiSyncStatusLoggedOut =>
      'Logged out. The sync key was deleted from secure storage.';

  @override
  String get ankiSyncStatusClearLoginFailed =>
      'Could not clear the saved login session';

  @override
  String get ankiSyncStatusOperationIncomplete =>
      'Operation did not finish. Check secure storage, network, and server address.';

  @override
  String get ankiSyncUnknown => 'Unknown';

  @override
  String get ankiSyncServerCollectionEmpty => 'Server collection is empty';

  @override
  String get ankiSyncServerCollectionAvailable =>
      'Server collection is available';

  @override
  String ankiSyncSchemaStatus(int schema, int usn, String modified) {
    return 'Schema version $schema · USN $usn · Modified $modified';
  }

  @override
  String get asrSettingsTooltip => 'Settings';

  @override
  String get asrClearTooltip => 'Clear selected audio';

  @override
  String get asrClearTitle => 'Clear selected audio?';

  @override
  String get asrClearDescription =>
      'This removes the selected audio from this task. Original files are kept.';

  @override
  String get asrLongPressToReorder => 'Long press to reorder';

  @override
  String get asrCompressionFollowProvider => 'Follow provider';

  @override
  String get asrCompressionTooltip => 'Compression for this task';

  @override
  String get asrPageTitle => 'Audio Transcription';

  @override
  String get clear => 'Clear';

  @override
  String get configure => 'Configure';

  @override
  String get asrModel => 'Recognition model';

  @override
  String get reselectModel => 'Please select a model again';

  @override
  String get selectAsrModel => 'Select a recognition model';

  @override
  String get enterPublicAudioUrl => 'Enter a public audio URL';

  @override
  String get recordingSelection => 'Recordings';

  @override
  String get audioFiles => 'Audio files';

  @override
  String get noAudioSelected => 'No audio files selected';

  @override
  String get supportedAudioFormats =>
      'Supports common audio formats such as WAV, MP3, M4A, and OGG';

  @override
  String asrSelectedAudioCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count audio files selected',
      one: '$count audio file selected',
      zero: 'No audio files selected',
    );
    return '$_temp0';
  }

  @override
  String asrSelectedAudioCountShort(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count audio files selected',
      one: '$count audio file selected',
    );
    return '$_temp0';
  }

  @override
  String get asrReselect => 'Select again';

  @override
  String get asrUrlLabel => 'URL | Public link';

  @override
  String get asrErrorDetails => 'View error details';

  @override
  String get asrResultSaved => 'Transcription result saved';

  @override
  String get asrWorking => 'Transcribing…';

  @override
  String get asrStart => 'Start transcription';

  @override
  String get saveTo => 'Save to';

  @override
  String get rootFolder => 'Root folder';

  @override
  String get chooseSaveFolder => 'Choose a folder';

  @override
  String get linkAlreadyAdded => 'This link is already in the list';

  @override
  String get chooseAudioSource => 'Choose an audio source';

  @override
  String get inAppRecordings => 'In-app recordings';

  @override
  String get chooseGeneratedRecordings => 'Choose from generated recordings';

  @override
  String get systemAudioFiles => 'System audio files';

  @override
  String get chooseDeviceAudioFiles => 'Choose files from your device';

  @override
  String get cannotReadAudioFile => 'Could not read the audio file';

  @override
  String chooseAudioFileFailed(String details) {
    return 'Could not select audio file: $details';
  }

  @override
  String get chooseInAppRecording => 'Choose in-app recordings';

  @override
  String get noRecordings => 'No recordings';

  @override
  String durationSeconds(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '$seconds secs',
      one: '$seconds sec',
    );
    return '$_temp0';
  }

  @override
  String get asrNeedsProvider =>
      'Configure an audio transcription provider and model in Settings first';

  @override
  String get asrModelUnavailable =>
      'The original recognition model is unavailable or cannot be verified. Please select a model again.';

  @override
  String get asrUrlProviderRemoveFiles =>
      'This provider uploads audio by URL. Remove local audio files and try again.';

  @override
  String get asrFileProviderRemoveUrls =>
      'This provider uploads audio files and does not support transcription by link. Remove links and try again.';

  @override
  String asrTaskStartFailed(String details) {
    return 'Could not start the task: $details';
  }

  @override
  String get asrInvalidUrl =>
      'Invalid URL. It must start with http:// or https://';

  @override
  String get asrEnterAudioUrl => 'Enter an audio URL';

  @override
  String get asrUrlProviderHelp =>
      'This provider uploads audio by URL. Enter a public audio URL (http/https).';

  @override
  String get cancel => 'Cancel';

  @override
  String get add => 'Add';

  @override
  String get ttsPageTitle => 'Audio';

  @override
  String ttsAudioImportedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count audio files imported',
      one: '$count audio file imported',
    );
    return '$_temp0';
  }

  @override
  String ttsImportFailed(String details) {
    return 'Import failed: $details';
  }

  @override
  String get ttsFileReadFailed => 'Could not read file data';

  @override
  String get ttsExportAudioFile => 'Export audio file';

  @override
  String ttsExportedTo(String path) {
    return 'Exported to: $path';
  }

  @override
  String ttsExportFailed(String details) {
    return 'Export failed: $details';
  }

  @override
  String get ttsConfirmRegenerate => 'Confirm regeneration';

  @override
  String ttsRegenerateConfirmFile(String fileName) {
    return 'Regenerate audio “$fileName”?';
  }

  @override
  String get ttsRegenerateOverwrite =>
      'The original audio file will be replaced after regeneration.';

  @override
  String get ttsRegenerate => 'Regenerate audio';

  @override
  String ttsCopiedFailed(String details) {
    return 'Could not copy: $details';
  }

  @override
  String get ttsChooseExportFolder => 'Choose export folder';

  @override
  String get ttsExportAudio => 'Export audio';

  @override
  String ttsExportedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files exported',
      one: '$count file exported',
    );
    return '$_temp0';
  }

  @override
  String get ttsFolderExport => 'Export folder';

  @override
  String get ttsWebFolderExportHelp =>
      'Your browser cannot choose an export folder. A ZIP file will be downloaded with the folder structure preserved.';

  @override
  String get ttsDownloadZip => 'Download ZIP file';

  @override
  String get ttsExportAudioFolder => 'Export audio folder';

  @override
  String get ttsRecord => 'Record';

  @override
  String get ttsImport => 'Import';

  @override
  String get ttsPlay => 'Play';

  @override
  String get ttsExportLocal => 'Export to device';

  @override
  String get ttsRegenerateQuestion => 'Regenerate';

  @override
  String get ttsNeedsProvider =>
      'Configure a speech synthesis provider and model in Settings first';

  @override
  String get ttsAddedToTasks =>
      'Added to the task list. Generating in the background…';

  @override
  String get ttsCreateTitle => 'Speech Synthesis';

  @override
  String get ttsOriginalTitle => 'Recording title';

  @override
  String get ttsUseOriginalTitle => 'Use original title';

  @override
  String get ttsAudioFileNameHint => 'Saved audio file name (optional)';

  @override
  String get ttsTextToConvert => 'Text to convert';

  @override
  String get ttsSpeechContent => 'Speech content';

  @override
  String get ttsTextHint => 'Enter text to convert to speech…';

  @override
  String get ttsFullscreenEdit => 'Edit in full screen';

  @override
  String ttsTextLimitWarning(int limit) {
    return 'Text exceeds the limit (maximum $limit characters)';
  }

  @override
  String get ttsImportText => 'Import text';

  @override
  String get ttsPaste => 'Paste text';

  @override
  String get ttsImportTextFiles => 'Import TXT or Markdown files';

  @override
  String get ttsClipboardEmpty => 'The clipboard has no text.';

  @override
  String ttsTextImportFailed(String details) {
    return 'Text import failed: $details';
  }

  @override
  String get ttsLongPressToSort => 'Long press to drag and reorder';

  @override
  String get ttsReplaceText => 'Replace text';

  @override
  String get ttsAppendText => 'Append to end';

  @override
  String get ttsReplaceTextConfirm =>
      'Replace the current conversion text with the imported files?';

  @override
  String get ttsClearDraft => 'Clear draft';

  @override
  String get ttsClearDraftConfirm =>
      'This clears the title, conversion text, voice instructions, and custom parameter values. It does not delete saved audio files.';

  @override
  String get ttsRemoveImportedFile => 'Remove file';

  @override
  String get ttsKeepCurrentText => 'Keep current text';

  @override
  String get ttsReplaceAfterPicking =>
      'Confirm replacement after choosing files';

  @override
  String get ttsImportTextDescription => 'Choose one or more text files';

  @override
  String get ttsPasteTextDescription => 'Append clipboard text to the end';

  @override
  String get ttsTextImportUnsupportedFile =>
      'Unsupported file type. Choose a TXT or Markdown file.';

  @override
  String get ttsTextImportEmpty => 'The text file is empty.';

  @override
  String get ttsTextImportInvalidEncoding => 'The file is not valid UTF-8.';

  @override
  String get ttsTextImportTooLarge =>
      'The file or selection exceeds the 10 MB limit.';

  @override
  String get ttsTextImportReadError =>
      'Could not read the file. Try choosing it again.';

  @override
  String get ttsSynthesisConfig => 'Synthesis settings';

  @override
  String get ttsVoiceAndSoundHelp => 'Adjust the voice and sound';

  @override
  String get ttsProviderSettingsLead => 'in ';

  @override
  String get ttsProviderSettings => 'TTS provider settings';

  @override
  String get ttsProviderSettingsTail => ' to configure more parameters';

  @override
  String get ttsEditText => 'Edit text';

  @override
  String get ttsClose => 'Close';

  @override
  String get ttsVoice => 'Voice';

  @override
  String get ttsSelectVoice => 'Select a voice';

  @override
  String get ttsSpeed => 'Speed';

  @override
  String get ttsNormal => 'Normal';

  @override
  String get ttsVolume => 'Volume';

  @override
  String get ttsInstruction => 'Speaking style instruction';

  @override
  String get ttsInstructionHint =>
      'For example: Speak in a cheerful and excited tone';

  @override
  String get ttsCustomParams => 'Custom parameters';

  @override
  String ttsDefaultValue(Object value) {
    return 'Default: $value';
  }

  @override
  String get ttsGenerateRecording => 'Generate recording';

  @override
  String ttsSaveAs(String path, String name, String format) {
    return 'Save as: $path/$name.$format';
  }

  @override
  String get ttsChooseSaveFolder => 'Choose a folder';

  @override
  String get ttsFillTextError => 'Enter text to convert';

  @override
  String get voiceBatchTitle => 'Add voices in bulk';

  @override
  String get voiceBatchConfirm => 'Add selected voices';

  @override
  String get voiceBatchSeparator => 'Separator:';

  @override
  String get voiceBatchCustomSeparatorHint => 'Enter a custom separator';

  @override
  String get voiceBatchFieldOrder => 'Field order:';

  @override
  String get voiceBatchNameThenId => '1st = name, 2nd = ID';

  @override
  String get voiceBatchIdThenName => '1st = ID, 2nd = name';

  @override
  String voiceBatchColumnChoice(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Detected $count columns. Choose the starting column for the name/ID:',
      one:
          'Detected $count column. Choose the starting column for the name/ID:',
    );
    return '$_temp0';
  }

  @override
  String voiceBatchColumn(int index, String sample) {
    return 'Column $index: $sample';
  }

  @override
  String get voiceBatchSingleColumn =>
      'One column detected. All values will be used as IDs (name = ID).';

  @override
  String get voiceBatchInputHint =>
      'Separate name and ID with Tab, commas, semicolons, or vertical bars (one pair per line)';

  @override
  String get voiceBatchNoPreview => 'Nothing to preview';

  @override
  String get voiceName => 'Voice name';

  @override
  String get voiceId => 'Voice ID';

  @override
  String get status => 'Status';

  @override
  String get voiceNew => '✅ New';

  @override
  String get voiceIdExists => '⚠️ ID already exists';

  @override
  String voiceFormatError(String details) {
    return '❌ Format error$details';
  }

  @override
  String voiceDuplicateIds(int count, String ids) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count duplicate IDs found: $ids',
      one: '$count duplicate ID found: $ids',
    );
    return '$_temp0';
  }

  @override
  String get voiceInsufficientColumnData =>
      'Not enough data in the selected columns';

  @override
  String get voiceCustomSeparator => 'Custom…';

  @override
  String get voiceCommaSeparator => 'Comma (,)';

  @override
  String get voiceSemicolonSeparator => 'Semicolon (;)';

  @override
  String get voicePipeSeparator => 'Vertical bar (|)';

  @override
  String get voiceTabSeparator => 'Tab';

  @override
  String get voiceEditorTitle => 'Edit voices';

  @override
  String get save => 'Save';

  @override
  String get voiceAddRow => 'Add row';

  @override
  String get voiceBatchAdd => 'Add in bulk';

  @override
  String get voiceNoneAdd => 'No voices yet. Add one to get started.';

  @override
  String get delete => 'Delete';

  @override
  String get voiceDuplicateResolution =>
      'The following voice IDs are duplicated. Choose how to handle each one:';

  @override
  String get update => 'Update';

  @override
  String get skip => 'Skip';

  @override
  String voiceDuplicatesRemaining(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count duplicates remain',
      one: '$count duplicate remains',
    );
    return '$_temp0';
  }

  @override
  String get continueEditing => 'Continue editing';

  @override
  String get asrRetryIncomplete =>
      'Retry audio is incomplete. Clear the list and select all audio again.';

  @override
  String asrRetryAudioUnreadable(String details) {
    return 'Retry audio data could not be read. Select the audio again: $details';
  }

  @override
  String get asrLegacyRetryUnavailable =>
      'Legacy retry audio is unavailable. Select the audio again.';

  @override
  String get asrRetryDataUnreadable =>
      'Retry data could not be read. Select the audio again.';

  @override
  String get ttsSynthesisModel => 'Synthesis model';

  @override
  String get asrRetryUnavailable =>
      'Retry audio is unavailable. Select the audio again.';

  @override
  String get chatRequest => 'Request';

  @override
  String get chatResponse => 'Response';

  @override
  String get chatNoErrorDetails => 'No details available';

  @override
  String get ttsInstructionDescription =>
      'Describe tone, emotion, speed, accent, and other qualities in natural language. The model adjusts the synthesized voice accordingly.';

  @override
  String get audioPlayerSourceTextSource => 'Choose source text';

  @override
  String get audioPlayerChooseInAppText => 'Choose in app text';

  @override
  String get audioPlayerChooseSavedTextSubtitle =>
      'Choose a saved text file from the app';

  @override
  String get audioPlayerChooseSystemText => 'Choose system text file';

  @override
  String get audioPlayerChooseDeviceTextSubtitle =>
      'Choose a text file from device storage';

  @override
  String get audioPlayerSelectInAppText => 'Choose in app text';

  @override
  String get audioPlayerNoTextFiles => 'No text files yet';

  @override
  String audioPlayerCharacterCount(int count) {
    return '$count characters';
  }

  @override
  String audioPlayerSelectTextFailure(String error) {
    return 'Failed to select text: $error';
  }

  @override
  String get audioPlayerCannotReadTextFile => 'Unable to read text file';

  @override
  String audioPlayerUploadTextFailure(String error) {
    return 'Failed to upload source text: $error';
  }

  @override
  String get audioPlayerTextContentEmpty => 'Text is empty';

  @override
  String audioPlayerSaveTextFailure(String error) {
    return 'Failed to save source text: $error';
  }

  @override
  String get audioPlayerSourceTextUploaded => 'Source text uploaded';

  @override
  String get audioPlayerSourceTextUpdated => 'Source text updated';

  @override
  String get audioPlayerConfigureTtsProvider =>
      'Configure a TTS provider first';

  @override
  String get audioPlayerNoStreamingModels =>
      'No model supports streaming playback';

  @override
  String get audioPlayerSelectStreamingModel =>
      'Select a streaming playback model';

  @override
  String get audioPlayerProviderFallback => 'Provider';

  @override
  String audioPlayerStartStreaming(String model) {
    return 'Starting streaming playback: $model';
  }

  @override
  String audioPlayerFileNotFound(String path) {
    return 'Audio file not found: $path';
  }

  @override
  String get audioPlayerUnableToLoadAudio => 'Unable to load audio data';

  @override
  String get audioPlayerSourceText => 'Source text';

  @override
  String get audioPlayerNoSourceText => '(No source text)';

  @override
  String get audioPlayerUploadSourceText => 'Upload source text';

  @override
  String get audioPlayerEditSourceText => 'Edit source text';

  @override
  String get audioPlayerCompanionTextMissing => 'No companion text file found';

  @override
  String get audioPlayerPlaySelection => 'Play selection';

  @override
  String get audioPlayerGenerateSelection => 'Generate selection';

  @override
  String get audioPlayerPlaying => 'Playing...';

  @override
  String get audioPlayerPaused => 'Paused';

  @override
  String get audioPlayerPlaybackSpeed => 'Playback speed';

  @override
  String get audioPlayerFailed => 'Playback failed';

  @override
  String get audioPlayerRetry => 'Retry';

  @override
  String get audioPlayerLoading => 'Loading audio...';

  @override
  String get audioPlayerClose => 'Close';

  @override
  String get audioRecordingBrowserUnsupportedShort =>
      'Recording is not supported in the browser. Use the app version.';

  @override
  String get audioRecordingMicrophonePermissionRequired =>
      'Microphone permission is required to record';

  @override
  String audioRecordingStartFailure(String error) {
    return 'Failed to start recording: $error';
  }

  @override
  String audioRecordingPauseFailure(String error) {
    return 'Failed to pause recording: $error';
  }

  @override
  String audioRecordingResumeFailure(String error) {
    return 'Failed to resume recording: $error';
  }

  @override
  String get audioRecordingInvalidFile =>
      'Recording file is invalid. Record again.';

  @override
  String audioRecordingStopFailure(String error) {
    return 'Failed to stop recording: $error';
  }

  @override
  String get audioRecordingFileNotFound => 'Recording file not found';

  @override
  String get audioRecordingFileEmpty => 'Recording file is empty';

  @override
  String audioRecordingSaved(String name) {
    return 'Recording saved: $name';
  }

  @override
  String audioRecordingSaveFailure(String error) {
    return 'Failed to save recording: $error';
  }

  @override
  String get audioRecordingTitle => 'Recording';

  @override
  String get audioRecordingBrowserUnsupported =>
      'Recording is not supported in the browser';

  @override
  String get audioRecordingUseApp => 'Use the app version to record';

  @override
  String get audioRecordingDraftRecoveryHint =>
      'An unsaved recording draft was found. You can save it to the audio library.';

  @override
  String get audioRecordingRecording => 'Recording ●';

  @override
  String get audioRecordingPaused => 'Paused ||';

  @override
  String get audioRecordingPreparing => 'Preparing...';

  @override
  String get audioRecordingStart => 'Start recording';

  @override
  String get audioRecordingPause => 'Pause';

  @override
  String get audioRecordingStopping => 'Stopping...';

  @override
  String get audioRecordingStop => 'Stop';

  @override
  String get audioRecordingResume => 'Resume';

  @override
  String get audioRecordingSaving => 'Saving...';

  @override
  String get audioRecordingSave => 'Save recording';

  @override
  String get audioRecordingRecordAgain => 'Record again';

  @override
  String get audioRecordingWaveformPaused =>
      'Recording paused; waveform is frozen';

  @override
  String get audioRecordingWaveformLive => 'Live audio waveform';

  @override
  String get audioSeparationTitle => 'Video audio separation';

  @override
  String get audioSeparationChooseVideoSource => 'Choose video source';

  @override
  String get audioSeparationChooseAppAlbum => 'Choose from app library';

  @override
  String get audioSeparationChooseSavedVideoSubtitle =>
      'Choose a saved video from the app';

  @override
  String get audioSeparationChooseSystemAlbum => 'Choose from system storage';

  @override
  String get audioSeparationChooseDeviceVideoSubtitle =>
      'Choose a video file from device storage';

  @override
  String audioSeparationChooseVideoFailure(String error) {
    return 'Failed to choose video: $error';
  }

  @override
  String get audioSeparationTaskFailurePrefix => 'Audio extraction failed: ';

  @override
  String get audioSeparationEngineMissing =>
      'Audio separation engine not detected';

  @override
  String get audioSeparationEngineMissingHelp =>
      'Restart the app or check that its resources are complete.';

  @override
  String get audioSeparationNoVideoSelected => 'No video selected';

  @override
  String get audioSeparationSupportedFormatsHint =>
      'Supported formats: mp4, mov, m4v, 3gp';

  @override
  String get audioSeparationSuccess =>
      'Audio extracted and saved to the audio library';

  @override
  String get audioSeparationView => 'View';

  @override
  String audioSeparationSelectedVideoCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Selected $count videos',
      one: 'Selected $count video',
    );
    return '$_temp0';
  }

  @override
  String get audioSeparationExtracting => 'Extracting...';

  @override
  String get audioSeparationExtractAudio => 'Extract audio';

  @override
  String get audioSeparationSaveTo => 'Save to';

  @override
  String get audioSeparationChooseSaveFolder => 'Choose save folder';

  @override
  String get audioSeparationCannotReadVideoFile => 'Unable to read video file';

  @override
  String audioSeparationChooseVideoFileFailure(String error) {
    return 'Failed to select video file: $error';
  }

  @override
  String get audioSeparationUnknownFormat => 'Unknown';

  @override
  String audioSeparationUnsupportedFormats(String formats) {
    return 'Unsupported formats: $formats. Supported formats: MP4, MOV, M4V, 3GP.';
  }

  @override
  String get audioSeparationEngineUnavailable =>
      'Audio separation engine is unavailable.';

  @override
  String get backgroundOptimizationTitle => 'Background Optimization';

  @override
  String get backgroundOptimizationEnvironment => 'System Environment';

  @override
  String get backgroundOptimizationChecks => 'Background Service Status';

  @override
  String get backgroundOptimizationKeepAliveStrategies =>
      'Keep-Alive Strategies';

  @override
  String get backgroundOptimizationDetecting => 'Checking…';

  @override
  String get backgroundOptimizationUnsupportedStatus =>
      'Background services are not supported on this platform';

  @override
  String get backgroundOptimizationServiceRunning =>
      'Background service is running';

  @override
  String get backgroundOptimizationServiceStopped =>
      'Background service is not running';

  @override
  String get backgroundOptimizationServiceCheckFailed =>
      'Could not check background service status';

  @override
  String get backgroundOptimizationDesktopTrayUnavailable =>
      'The desktop tray is unavailable. Closing the window will exit the app.';

  @override
  String get backgroundOptimizationDesktopCloseExits =>
      'The app exits when the desktop window closes';

  @override
  String get backgroundOptimizationDesktopTrayKeepsAlive =>
      'The desktop tray keeps the app running';

  @override
  String get backgroundOptimizationStartFailed => 'Could not start the service';

  @override
  String get backgroundOptimizationStopFailed => 'Could not stop the service';

  @override
  String get backgroundOptimizationRestartFailed =>
      'Could not restart the service';

  @override
  String get backgroundOptimizationStopService => 'Stop Service';

  @override
  String get backgroundOptimizationRestartService => 'Restart Service';

  @override
  String get backgroundOptimizationStartService => 'Start Service';

  @override
  String get backgroundOptimizationRedetect => 'Check Again';

  @override
  String get backgroundOptimizationUnsupportedControl =>
      'Background service controls are not supported on this platform.';

  @override
  String get backgroundOptimizationCheckingBattery =>
      'Checking battery optimization status…';

  @override
  String get backgroundOptimizationBatteryIgnored =>
      'Battery optimization is disabled for this app';

  @override
  String get backgroundOptimizationBatteryMayKill =>
      'Battery optimization is enabled — background activity may be stopped';

  @override
  String get backgroundOptimizationIgnoreBattery =>
      'Disable Battery Optimization';

  @override
  String get backgroundOptimizationExactAlarm =>
      'Allow Exact Alarms (more reliable background activity)';

  @override
  String get backgroundOptimizationWatchdogTitle => 'AlarmManager Watchdog';

  @override
  String get backgroundOptimizationWatchdogDetail =>
      'When enabled, Android checks the background service every 5 minutes using a native alarm. If the system kills the process, the alarm restarts it.\n\nThe alarm still works while the device is in Doze mode and is rescheduled after a reboot.\n\nRecommended for users who rely heavily on background tasks.\nBattery impact: very low; the device wakes briefly for each check.';

  @override
  String get backgroundOptimizationSaveWatchdogFailed =>
      'Could not save the watchdog setting; it was not changed';

  @override
  String get backgroundOptimizationWatchdogActivationFailed =>
      'Could not activate the watchdog; background service status is unconfirmed';

  @override
  String get backgroundOptimizationColdStartTitle =>
      'Restore Service on App Launch';

  @override
  String get backgroundOptimizationColdStartDetail =>
      'When enabled, the app checks for and restores a previously running background service each time it opens.\n\nIf the system or user stops the app process, the background service restarts the next time you open the app.\n\nRecommended for all users.\nBattery impact: none; the app checks only once at launch.';

  @override
  String get backgroundOptimizationSaveColdStartFailed =>
      'Could not save the launch recovery setting; it was not changed';

  @override
  String get backgroundOptimizationBatteryReminderTitle =>
      'Battery Optimization Reminder';

  @override
  String get backgroundOptimizationBatteryReminderDetail =>
      'When enabled, this page shows the battery optimization status. If the app is not on the battery exemption list, you can open system settings to exempt it.\n\nAndroid battery optimization (Doze) limits background apps. Adding this app to the exemption list prevents the system from stopping it to save power.\n\nTurning this off only hides the reminder card; it does not change the app’s battery exemption.';

  @override
  String get backgroundOptimizationStrategyIntro =>
      'These strategies can be enabled independently. They are all on by default for the most reliable background activity. Turning one off affects only that strategy, not the background service itself.';

  @override
  String get backgroundOptimizationIosNoteTitle => 'iOS Background Tasks';

  @override
  String get backgroundOptimizationIosSupported =>
      'This version of iOS (26 or later) supports ongoing background tasks. Tasks usually continue when you switch apps or lock the screen, though the system may stop them when resources are low. You can view progress on the Lock Screen.';

  @override
  String get backgroundOptimizationIosUnsupported =>
      'This app build does not yet provide ongoing background tasks. While a task is running, return to the app every few minutes (about every 5–10 minutes; timing depends on iOS) to refresh its background time and prevent suspension.';

  @override
  String get backgroundOptimizationIosWarning =>
      'On every iOS version, do not swipe Stroom away in the app switcher. Doing so immediately stops all running tasks.';

  @override
  String get backgroundOptimizationDesktopIntro =>
      'Desktop systems do not have the mobile platforms’ process keep-alive mechanism, but the app can continue running after its window closes.';

  @override
  String get backgroundOptimizationCloseMinimizeTitle =>
      'Minimize on Window Close';

  @override
  String get backgroundOptimizationCloseMinimizeDetail =>
      'When enabled, clicking the window’s close button hides the app in the system tray instead of exiting. Background tasks continue running.\n\nRestore the window from the tray icon or its “Show Main Window” menu item. To exit, use the “Quit App” button below.\n\nRecommended for all desktop users.';

  @override
  String get backgroundOptimizationQuitApp => 'Quit App';

  @override
  String get backgroundOptimizationGotIt => 'Got it';

  @override
  String get backgroundOptimizationWebNoteTitle => 'Web Background Tasks';

  @override
  String get backgroundOptimizationWebNote =>
      'Browsers cannot keep apps running in the background. Closing or refreshing this tab, or the browser freezing an inactive background tab, immediately stops running tasks. Keep the Stroom tab open and in the foreground while tasks run.';

  @override
  String get backgroundOptimizationTutorial => 'Platform Guides';

  @override
  String get backgroundOptimizationTutorialDescription =>
      'View background optimization guides for each platform';

  @override
  String get backgroundOptimizationServiceCheckingDescription =>
      'Checking background service status…';

  @override
  String get backgroundOptimizationServiceUnknown =>
      'Background service status is unknown. Check again to confirm whether the service is running.';

  @override
  String get backgroundOptimizationServiceRunningDescription =>
      'The background service is running. Tasks can continue in the background.';

  @override
  String get backgroundOptimizationWebServiceUnsupported =>
      'Background services are not supported in web browsers. Keep this page open to continue tasks.';

  @override
  String get backgroundOptimizationLinuxTrayUnavailable =>
      'The desktop tray is unavailable (Linux builds require libayatana-appindicator3-dev). Closing the window will exit the app.';

  @override
  String get backgroundOptimizationDesktopTrayUnavailableDescription =>
      'The desktop tray is unavailable. Closing the window will exit the app.';

  @override
  String get backgroundOptimizationDesktopExitDescription =>
      'The app is set to exit when the desktop window closes. It will follow the existing exit confirmation flow and will not continue running in the tray.';

  @override
  String get backgroundOptimizationLinuxTrayDescription =>
      'The desktop tray is enabled. Closing the window hides the app in the system tray, where it continues running. Select “Show Main Window” in the tray menu to restore it. To exit completely, select “Quit Stroom” from the tray menu.';

  @override
  String get backgroundOptimizationDesktopTrayDescription =>
      'The desktop tray is enabled. Closing the window minimizes the app to the system tray, where it continues running. Click the tray icon or select “Show Main Window” from its menu to restore the window. To exit completely, select “Quit Stroom” from the tray menu.';

  @override
  String get backgroundOptimizationServiceNotRunningDescription =>
      'The background service is not running. Select “Start Service” below, or view the platform guides to learn how to optimize background activity.';

  @override
  String get notificationSettingsPageTitle =>
      'Notification Permission Settings';

  @override
  String get notificationSettingsWebUnsupported =>
      'Notifications are not supported in web browsers';

  @override
  String get notificationSettingsChecking => 'Checking…';

  @override
  String get notificationSettingsPermissionGranted =>
      'Notification permission granted';

  @override
  String get notificationSettingsPermissionDenied =>
      'Notification permission not granted';

  @override
  String get notificationSettingsPermissionRestricted =>
      'Notification permission restricted';

  @override
  String get notificationSettingsPermissionBlocked =>
      'Notification permission permanently blocked';

  @override
  String get notificationSettingsPermissionProvisional =>
      'Provisional notification permission';

  @override
  String get notificationSettingsWebGuide =>
      'System notifications are not supported in web browsers.';

  @override
  String get notificationSettingsCheckingPermission =>
      'Checking notification permission…';

  @override
  String get notificationSettingsPermissionGrantedGuide =>
      'Notification permission is granted. You can enable task completion notifications to receive system alerts when a task completes or fails.';

  @override
  String get notificationSettingsPermissionDeniedGuide =>
      'Notification permission has not been granted. Select the button below to request permission, or enable notifications for Stroom in system settings.';

  @override
  String get notificationSettingsPermissionRestrictedGuide =>
      'Notification permission is restricted by the system, for example by parental controls. Check Stroom’s notification settings in system settings.';

  @override
  String get notificationSettingsEnvironment => 'System Environment';

  @override
  String get notificationSettingsPermissionSection => 'Notification Permission';

  @override
  String get notificationSettingsPlatformGuides => 'Platform Guide';

  @override
  String get notificationSettingsGuideIntro =>
      'Follow these steps for your operating system to enable notifications for Stroom.';

  @override
  String get notificationSettingsTaskCompleteTitle =>
      'Task Completion Notifications';

  @override
  String get notificationSettingsTaskCompleteDescription =>
      'Send a notification when a task completes or fails';

  @override
  String get notificationSettingsCheckAgain => 'Check Again';

  @override
  String get notificationSettingsOpenSystemSettings => 'Open System Settings';

  @override
  String get notificationSettingsRequestPermission => 'Request Permission';

  @override
  String get notificationSettingsGuideUnsupported =>
      'Notification setup guides are not available for this platform.';

  @override
  String get notificationSettingsUsageReason =>
      'To send notifications when tasks complete';

  @override
  String get notificationSettingsAndroidEnableTitle => 'Enable Notifications';

  @override
  String get notificationSettingsAndroidEnableDescription =>
      'Go to Settings → Apps → Stroom → Notification Management and allow notifications. If you cannot find Stroom, make sure it is installed. If notifications are disabled, turn them on.';

  @override
  String get notificationSettingsAndroidDndTitle => 'Check Do Not Disturb';

  @override
  String get notificationSettingsAndroidDndDescription =>
      'Go to Settings → Sound & Vibration → Do Not Disturb. Make sure it is off or that Stroom notifications are allowed.';

  @override
  String get notificationSettingsAndroidPopupTitle =>
      'Allow Notifications to Pop Up';

  @override
  String get notificationSettingsAndroidPopupDescription =>
      'Some Android systems, such as MIUI, EMUI, and ColorOS, require “Allow notifications” and “Allow pop-ups” to be enabled in App Info. Also consider turning off “Notification filtering” or “Smart notifications” for the app.';

  @override
  String get notificationSettingsReturnTitle => 'Return to This Page';

  @override
  String get notificationSettingsAndroidReturnDescription =>
      'After changing these settings, select “Check Again” to confirm the permission status. When permission is granted, you can enable task completion notifications.';

  @override
  String get notificationSettingsIosEnableDescription =>
      'Go to Settings → Notifications → Stroom and turn on “Allow Notifications”. Also enable Banners and Notification Center to stay up to date on task status.';

  @override
  String get notificationSettingsIosFocusTitle => 'Turn Off Focus';

  @override
  String get notificationSettingsIosFocusDescription =>
      'Go to Settings → Focus. Make sure Focus is off or add Stroom to the list of allowed apps. Focus can silence app notifications.';

  @override
  String get notificationSettingsIosReturnDescription =>
      'After changing these settings, select “Check Again” to confirm the permission status. On iOS, notification permission usually must be enabled manually in system settings.';

  @override
  String get notificationSettingsWindowsEnableTitle =>
      'Enable System Notifications';

  @override
  String get notificationSettingsWindowsEnableDescription =>
      'Go to Settings → System → Notifications & actions and turn on “Get notifications from apps and other senders”. Find Stroom in the app list below and make sure its notifications are on.';

  @override
  String get notificationSettingsWindowsFocusTitle =>
      'Add a Focus Assist Exception';

  @override
  String get notificationSettingsWindowsFocusDescription =>
      'Go to Settings → System → Focus Assist. Add Stroom to “Priority only” or turn Focus Assist off; Focus Assist can silence notifications.';

  @override
  String get notificationSettingsMacEnableTitle => 'Enable Notifications';

  @override
  String get notificationSettingsMacEnableDescription =>
      'Go to System Settings → Notifications → Stroom and turn on “Allow Notifications”. Also enable Banners and Notification Center.';

  @override
  String get notificationSettingsMacFocusDescription =>
      'Go to System Settings → Focus. Make sure Focus is off or add Stroom to the list of allowed apps.';

  @override
  String get notificationSettingsLinuxDesktopTitle =>
      'Check Desktop Notification Settings';

  @override
  String get notificationSettingsLinuxDesktopDescription =>
      'Depending on your desktop environment (GNOME, KDE, XFCE, etc.), go to System Settings → Notifications, find Stroom, and make sure notifications are on.';

  @override
  String get notificationSettingsLinuxDaemonTitle =>
      'Check the Notification Daemon';

  @override
  String get notificationSettingsLinuxDaemonDescription =>
      'Linux desktop environments need a notification daemon, such as notify-osd or dunst, to show system notifications. Make sure one is installed and running.';

  @override
  String get backupRestorePageTitle => 'Backup and Restore';

  @override
  String get backupRestoreSelectBackupCategory =>
      'Select at least one data category to back up';

  @override
  String get backupRestorePreparingData => 'Preparing data…';

  @override
  String get backupRestoreExportingBackup => 'Exporting backup';

  @override
  String get backupRestoreCollectingDatabase => 'Collecting database records…';

  @override
  String get backupRestoreProcessingSettings => 'Processing settings…';

  @override
  String get backupRestoreAddingTasks => 'Adding task files…';

  @override
  String get backupRestoreAddingPictures => 'Adding image files…';

  @override
  String get backupRestoreAddingAudio => 'Adding audio files…';

  @override
  String get backupRestoreAddingVideo => 'Adding video files…';

  @override
  String get backupRestoreAddingText => 'Adding text files…';

  @override
  String get backupRestoreAddingChat => 'Adding chat history and attachments…';

  @override
  String get backupRestoreCompressing => 'Compressing archive…';

  @override
  String get backupRestoreCompleted => 'Complete';

  @override
  String get backupRestoreSelectRestoreCategory =>
      'Select at least one data category to restore';

  @override
  String get backupRestoreConfirmRestore => 'Confirm Restore';

  @override
  String get backupRestoreSelectedCategories => 'Selected data categories:';

  @override
  String get backupRestoreRestoreInfo =>
      'Selected categories found in the backup will be restored to this device. All categories except built-in browser cookies replace the corresponding local data. Cookies are written by domain, name, and path; local cookies not included in the backup are preserved. Unselected categories and categories missing from the backup remain unchanged. Missing categories are skipped with a notice.';

  @override
  String get backupRestoreRestartNotice =>
      'Restart the app after restoring for the changes to take effect. Make sure your current work is saved.';

  @override
  String get backupRestoreCancel => 'Cancel';

  @override
  String get backupRestoreConfirmRestoreButton => 'Restore';

  @override
  String get backupRestoreIncompleteTitle => 'Restore Incomplete';

  @override
  String get backupRestoreIncompleteMessage =>
      'Data could not be fully restored and some data may have been cleared. Restart the app and try again.';

  @override
  String get backupRestoreSelectClearCategory =>
      'Select at least one data category to clear';

  @override
  String get backupRestoreClearingData => 'Clearing Data';

  @override
  String get backupRestoreDeletingCategories =>
      'Deleting selected data categories…';

  @override
  String get backupRestoreClearedTitle => 'Data Cleared';

  @override
  String get backupRestorePartiallyClearedTitle => 'Some Data Cleared';

  @override
  String get backupRestoreClearedMessage =>
      'Selected data was cleared. Restart the app for the changes to take effect.';

  @override
  String get backupRestorePartialClearMessage =>
      'Other selected data was cleared. This platform cannot fully clear built-in browser website storage (localStorage, IndexedDB, etc.), so browser data that could not be cleared remains. Restart the app for the cleared data to take effect.';

  @override
  String backupRestoreClearFailed(String error) {
    return 'Could not clear data: $error';
  }

  @override
  String get backupRestoreClearIncompleteTitle => 'Clear Incomplete';

  @override
  String get backupRestoreClearIncompleteMessage =>
      'Some data could not be cleared. Restart the app and try clearing it again.';

  @override
  String backupRestoreAnkiExportSuccess(String path) {
    return 'Anki deck exported to: $path';
  }

  @override
  String backupRestoreExportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get backupRestoreApkgRequired => 'Select an .apkg file';

  @override
  String backupRestoreImportFailed(String error) {
    return 'Import failed: $error';
  }

  @override
  String backupServiceExportSavedTo(String location) {
    return 'Backup saved to: $location';
  }

  @override
  String backupServiceExportFailed(String error) {
    return 'Backup failed: $error';
  }

  @override
  String backupServiceRestoreFailed(String error) {
    return 'Restore failed: $error';
  }

  @override
  String get backupServiceNoBackupFolderSelected =>
      'No backup folder has been selected. Authorize one during startup.';

  @override
  String get backupRestoreRestoreSuccessTitle => 'Data Restored';

  @override
  String get backupRestoreRestoredMessage =>
      'Data was restored from the backup. Restart the app to use the restored data.';

  @override
  String get backupRestoreExitApp => 'Quit App';

  @override
  String get backupRestoreRestartNow => 'Restart Now';

  @override
  String get backupRestoreSkippedTitle => 'Some Data Skipped';

  @override
  String get backupRestoreNothingRestoredTitle => 'No Data Restored';

  @override
  String get backupRestoreGotIt => 'Got it';

  @override
  String backupRestoreSkippedCategories(String categories) {
    return 'The backup did not confirm restorable content for these selected categories, so they were skipped and existing data was kept: $categories.';
  }

  @override
  String get backupRestoreSkippedTasksLegacy =>
      'In older backups, an empty task file cannot distinguish an empty task list from tasks not exported by that platform. To avoid overwriting current tasks, the task category was skipped and existing data was kept.';

  @override
  String get backupRestoreSkippedCookies =>
      'The backup contains no built-in browser cookies to import, so this category was skipped and existing cookies were kept.';

  @override
  String get backupRestoreSkippedWebsiteData =>
      'The website storage directory in this older backup was skipped. Cookies can still be imported separately if the archive contains them and that category is selected.';

  @override
  String get backupRestoreApkgTitle => 'Anki Deck';

  @override
  String get backupRestoreApkgInfoTitle => 'Import or Export an Anki Deck';

  @override
  String get backupRestoreApkgInfoMessage =>
      'Includes card information only, not media';

  @override
  String get backupRestoreApkgDescription =>
      'Import or export Anki decks in .apkg format';

  @override
  String get backupRestoreExportingApkg => 'Exporting…';

  @override
  String get backupRestoreExportApkg => 'Export .apkg';

  @override
  String get backupRestoreImportingApkg => 'Importing…';

  @override
  String get backupRestoreImportApkg => 'Import .apkg';

  @override
  String get backupRestoreCategoryHeading =>
      'Choose Data Categories to Back Up or Restore';

  @override
  String get backupRestoreExporting => 'Exporting…';

  @override
  String get backupRestoreExportBackup => 'Export Backup';

  @override
  String get backupRestoreRestoring => 'Restoring…';

  @override
  String get backupRestoreChooseBackup => 'Choose Backup File and Restore';

  @override
  String get backupRestoreClearSelected => 'Clear Selected Data';

  @override
  String get backupRestoreClearDescription =>
      'Clear the selected data categories directly without a backup file. Unselected categories will remain unchanged. This action cannot be undone.';

  @override
  String get backupRestoreClearing => 'Clearing…';

  @override
  String get backupRestoreCategoryChat => 'Chat History and Attachments';

  @override
  String get backupRestoreCategoryChatDescription =>
      'Chat conversations, message content, and attachments';

  @override
  String get backupRestoreCategorySettings => 'Settings';

  @override
  String get backupRestoreCategorySettingsDescription =>
      'App configuration, provider settings, and interface preferences';

  @override
  String get backupRestoreCategoryPictures => 'Images';

  @override
  String get backupRestoreCategoryPicturesDescription =>
      'Photos and thumbnails';

  @override
  String get backupRestoreCategoryAudio => 'Audio';

  @override
  String get backupRestoreCategoryAudioDescription =>
      'Speech synthesis and recordings';

  @override
  String get backupRestoreCategoryVideos => 'Videos';

  @override
  String get backupRestoreCategoryVideosDescription => 'Video files';

  @override
  String get backupRestoreCategoryTexts => 'Text';

  @override
  String get backupRestoreCategoryTextsDescription => 'Text documents';

  @override
  String get backupRestoreCategoryTasks => 'Tasks';

  @override
  String get backupRestoreCategoryTasksDescription => 'Background task records';

  @override
  String get backupRestoreCategoryAnki => 'Anki Flashcard Data';

  @override
  String get backupRestoreCategoryAnkiDescription => 'Anki database';

  @override
  String get backupRestoreAnkiDataInfoTitle => 'Anki Flashcard Data';

  @override
  String get backupRestoreAnkiDataInfoMessage =>
      'Backing up or restoring Anki flashcard data also includes card media in the collection.media directory.';

  @override
  String get backupRestoreAnkiDataInfoTooltip => 'About Anki Flashcard Data';

  @override
  String get backupRestoreCategoryBrowser => 'Built-in Browser Data';

  @override
  String get backupRestoreCategoryBrowserDescription =>
      'Backs up and restores cookies only; clearing also removes supported website storage';

  @override
  String get backupRestoreViewInfo => 'View information';

  @override
  String get backupRestoreApkgInfoTooltip =>
      'About Anki Deck Import and Export';

  @override
  String get backupRestoreConfirmClear => 'Confirm Clear';

  @override
  String get backupRestoreClearCategoriesIntro =>
      'The following data categories will be cleared without using a backup file:';

  @override
  String get backupRestoreBrowserClearUnsupported =>
      'This platform cannot fully clear built-in browser website storage (localStorage, IndexedDB, etc.). Confirming clears the other selected data; browser data that cannot be cleared will remain.';

  @override
  String get backupRestoreUnselectedUnchanged =>
      'Unselected categories will remain unchanged.';

  @override
  String get backupRestoreClearWarning =>
      'This action cannot be undone. Restart the app after clearing for the changes to take effect.';

  @override
  String backupRestoreConfirmClearCountdown(int seconds) {
    return 'Clear ($seconds)';
  }

  @override
  String get backgroundOptimizationBrowserEnvironment => 'Browser environment';

  @override
  String get backupRestoreIntro =>
      'Export selected data categories manually. During import, only selected categories found in the archive are restored. A missing category or required file is skipped with a notice, and unselected categories remain unchanged. You can also clear selected categories directly.';

  @override
  String get backupRestoreOtherSelectedRestored =>
      'The other selected data was restored. Restart the app for the changes to take effect.';

  @override
  String get notificationSettingsPermissionBlockedGuide =>
      'Notifications are blocked. Open system settings and allow notifications for Stroom.';

  @override
  String get notificationSettingsPermissionBlockedAndroid =>
      'Notifications are blocked. Go to System Settings → Apps → Stroom → Notification Management and allow notifications.';

  @override
  String get notificationSettingsPermissionBlockedIos =>
      'Notifications are blocked. Go to System Settings → Stroom → Notifications and allow notifications.';

  @override
  String get textPreviewDiscardEditsTitle => 'Discard edits?';

  @override
  String get textPreviewUnsavedChangesConfirm =>
      'You have unsaved changes. Are you sure you want to discard them?';

  @override
  String get textPreviewCancel => 'Cancel';

  @override
  String get textPreviewDiscard => 'Discard';

  @override
  String get textPreviewFontSize => 'Adjust font size';

  @override
  String get textPreviewRestoreDefault => 'Restore default';

  @override
  String get textPreviewClose => 'Close';

  @override
  String textPreviewSaveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String get textPreviewUndo => 'Undo';

  @override
  String get textPreviewRedo => 'Redo';

  @override
  String get textPreviewSave => 'Save';

  @override
  String get textPreviewEdit => 'Edit';

  @override
  String get textPreviewChartEdit => 'Edit chart';

  @override
  String textStorageSkipUnsupportedFormat(String format) {
    return 'Skipped unsupported format: $format';
  }

  @override
  String textStorageImportSuccess(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '# text files',
      one: '# text file',
    );
    return 'Imported $_temp0';
  }

  @override
  String textStorageImportFailed(String error) {
    return 'Import failed: $error';
  }

  @override
  String get textStorageSaved => 'Text saved';

  @override
  String get textStorageLoadFailed => 'Unable to load text content';

  @override
  String get textStorageReadFailed => 'Failed to read file data';

  @override
  String get textStorageExportTitle => 'Export text';

  @override
  String textStorageExportedTo(String path) {
    return 'Exported to: $path';
  }

  @override
  String textStorageExportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get textStorageChooseExportDirectory => 'Choose export directory';

  @override
  String get textStorageFolderExportTitle => 'Export folder';

  @override
  String get textStorageWebFolderExportInfo =>
      'The browser cannot select an export directory. A ZIP file that preserves the folder structure will be downloaded.';

  @override
  String get textStorageCancel => 'Cancel';

  @override
  String get textStorageDownloadZip => 'Download ZIP file';

  @override
  String textStorageExportedFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '# files',
      one: '# file',
    );
    return 'Exported $_temp0';
  }

  @override
  String get textStorageExportFolderTitle => 'Export text folder';

  @override
  String textStorageCopyFailed(String error) {
    return 'Copy failed: $error';
  }

  @override
  String get textStorageCreateNew => 'New';

  @override
  String get textStorageImport => 'Import';

  @override
  String get textStorageTitle => 'Text';

  @override
  String get textStorageExportToLocal => 'Export to local';

  @override
  String get textCreateEnterTitle => 'Please enter a title';

  @override
  String textCreateSaveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String get textCreateNewTitle => 'New';

  @override
  String get textCreateSave => 'Save';

  @override
  String get textCreateTitleLabel => 'Title';

  @override
  String get textCreateTitleHint => 'Enter text title';

  @override
  String get textCreateFormatLabel => 'Format';

  @override
  String get textCreateContentLabel => 'Text content';

  @override
  String get textCreateContentHint => 'Enter text content...';

  @override
  String platformTutorialPlatformSubtitle(Object platform) {
    return '$platform background optimization tutorial';
  }

  @override
  String platformTutorialDetailTitle(Object platform) {
    return '$platform background running guide';
  }

  @override
  String platformTutorialGuideTitle(Object platform) {
    return '$platform background optimization guide';
  }

  @override
  String platformTutorialGuideIntro(Object platform) {
    return 'These steps can help optimize Stroom’s background experience on $platform devices so tasks can continue running in the background.';
  }

  @override
  String get platformTutorialStepsHeading => 'Optimization steps';

  @override
  String get platformTutorialTipsHeading => 'Tip';

  @override
  String get platformTutorialTipsDescription =>
      'After completing these settings, return to the “Background Optimization” page and check that the status has updated. If you still have problems, see another platform’s guide or report the issue on GitHub.';

  @override
  String get platformTutorialAndroidStep1Title =>
      'Turn off battery optimization';

  @override
  String get platformTutorialAndroidStep1Description =>
      'Open Settings → Apps → Stroom → Battery, then choose “Unrestricted” or “Don’t optimize.” You can also tap “Ignore battery optimization” on this app’s “Background Optimization” page to add Stroom to the system power-saving allowlist. Paths vary by device brand.';

  @override
  String get platformTutorialAndroidStep2Title => 'Allow background activity';

  @override
  String get platformTutorialAndroidStep2Description =>
      'Open Settings → Apps → Stroom and enable “Allow background activity” and “Allow auto-start.” Some phones also require allowing auto-start in Security Center or Phone Manager.';

  @override
  String get platformTutorialAndroidStep3Title => 'Lock the background process';

  @override
  String get platformTutorialAndroidStep3Description =>
      'In the recent-apps view, swipe down on the Stroom card or tap its lock icon to prevent the system from clearing the app.';

  @override
  String get platformTutorialAndroidStep4Title =>
      'Allow notifications (Android 13+)';

  @override
  String get platformTutorialAndroidStep4Description =>
      'Android 13 and later require notification permission. Without it, the foreground notification for the background service is hidden, though the service still runs. The app requests permission when you first tap “Start service,” or you can enable it in Settings → Apps → Stroom → Notifications.';

  @override
  String get platformTutorialAndroidStep5Title => 'Ignore battery optimization';

  @override
  String get platformTutorialAndroidStep5Description =>
      'When you enable “Task completion notifications” in Stroom, the app requests the related permission. You can also check that Stroom is set to “Don’t optimize” in Settings → Apps → Special app access → Battery optimization.';

  @override
  String get platformTutorialAndroidStep6Title =>
      'Auto-start and background management on Android devices';

  @override
  String get platformTutorialAndroidStep6Description =>
      'Device manufacturers often add their own background controls:\n• Xiaomi/Redmi (MIUI/HyperOS): Settings → Apps → Permissions → Autostart; allow Stroom. Then open Battery → App battery saver → Stroom → No restrictions.\n• Huawei/Honor (EMUI/HarmonyOS): Settings → Apps → App launch → Stroom → Manage manually; allow auto-launch, secondary launch, and background activity.\n• OPPO/OnePlus/realme (ColorOS): Settings → Battery → App battery management → Stroom; allow full background activity.\n• vivo/iQOO (OriginOS): iManager → App management → Autostart; allow Stroom.';

  @override
  String get platformTutorialAndroidStep7Title =>
      'Turn off lock-screen cleanup and power-saving modes';

  @override
  String get platformTutorialAndroidStep7Description =>
      'Open Settings → Battery and turn off “Power saving” or “Ultra power saving.” Also set “Clear memory after locking” to “Don’t clear.” Power-saving modes restrict background activity and may affect task completion.';

  @override
  String get platformTutorialIosStep1Title => 'Enable Background App Refresh';

  @override
  String get platformTutorialIosStep1Description =>
      'Open Settings → General → Background App Refresh, find Stroom, and turn it on. Choose “Wi-Fi & Cellular Data” for the best experience.';

  @override
  String get platformTutorialIosStep2Title => 'Allow notifications';

  @override
  String get platformTutorialIosStep2Description =>
      'Open Settings → Notifications → Stroom and turn on “Allow Notifications.” Enable both banners and Notification Center so you can see task updates promptly.';

  @override
  String get platformTutorialIosStep3Title => 'Turn off Low Power Mode';

  @override
  String get platformTutorialIosStep3Description =>
      'Open Settings → Battery and turn off “Low Power Mode.” The system restricts background activity while this mode is on.';

  @override
  String get platformTutorialIosStep4Title =>
      'Understand iOS background limits';

  @override
  String get platformTutorialIosStep4Description =>
      'Versions before iOS 26 do not allow apps to stay in the background like Android apps. The system gives apps brief execution time only at certain times, such as Background App Refresh, location updates, or audio playback, and may suspend long-running tasks. We recommend:\n• Keep Stroom in the foreground for long-running tasks.\n• Return to the app periodically to refresh its background time.\n• Turn on “Task completion notifications” for important tasks.';

  @override
  String get platformTutorialIosStep5Title => 'Background tips while tasks run';

  @override
  String get platformTutorialIosStep5Description =>
      'iOS 26 and later support persistent background tasks. Tasks usually continue if you switch apps or lock the screen, though the system may stop them when resources are scarce; progress appears on the Lock Screen.\n\nEarlier iOS versions do not support persistent background tasks. Return to the app every few minutes (5–10 minutes is a guideline; the system decides) to refresh background time and prevent suspension.\n\nOn every version, do not swipe Stroom away in the app switcher; doing so immediately stops all running tasks.';

  @override
  String get platformTutorialIosStep6Title => 'Keep the app in the foreground';

  @override
  String get platformTutorialIosStep6Description =>
      'On versions earlier than iOS 26, apps have limited background time. For long-running tasks, keep Stroom in the foreground or return to it periodically to extend that time.';

  @override
  String get platformTutorialWindowsStep1Title =>
      'Minimize when closing the window';

  @override
  String get platformTutorialWindowsStep1Description =>
      'By default, clicking the window’s close button minimizes Stroom to the system tray (near the clock) so it can keep running. Restore it from the tray icon or “Show main window” menu. Do not quit while tasks are running. To exit, use “Exit application completely” on the “Background Optimization” page or choose “Quit Stroom” from the tray menu.';

  @override
  String get platformTutorialWindowsStep2Title => 'Turn off Battery Saver';

  @override
  String get platformTutorialWindowsStep2Description =>
      'Open Settings → System → Power & sleep and turn off Battery Saver. Alternatively, configure it to turn on only when the battery falls below a chosen level.';

  @override
  String get platformTutorialWindowsStep3Title => 'Allow background apps';

  @override
  String get platformTutorialWindowsStep3Description =>
      'Open Settings → Privacy & security → Background apps, find Stroom, and make sure it is enabled. On Windows 11, go to Settings → Apps → Installed apps → Stroom → Advanced options → Background app permissions and choose “Always.”';

  @override
  String get platformTutorialWindowsStep4Title =>
      'Turn off sleep mode (optional)';

  @override
  String get platformTutorialWindowsStep4Description =>
      'To keep Stroom running for long periods, open Settings → System → Power and set “Sleep” to “Never” (when plugged in only).';

  @override
  String get platformTutorialWindowsStep5Title => 'Add Stroom to startup';

  @override
  String get platformTutorialWindowsStep5Description =>
      'Open Task Manager (Ctrl+Shift+Esc) → Startup, find Stroom, and right-click “Enable.” Or open Settings → Apps → Startup and turn on Stroom.';

  @override
  String get platformTutorialMacosStep1Title =>
      'Minimize when closing the window';

  @override
  String get platformTutorialMacosStep1Description =>
      'By default, closing the window keeps Stroom running in the menu bar (top-right of the screen). Click its menu bar icon or choose “Show main window” to restore it. Do not quit while tasks are running. To exit, use “Exit application completely” on the “Background Optimization” page or choose “Quit Stroom” from the menu bar menu.';

  @override
  String get platformTutorialMacosStep2Title => 'Allow notifications';

  @override
  String get platformTutorialMacosStep2Description =>
      'Open System Settings → Notifications → Stroom and turn on “Allow Notifications.” We recommend enabling both banners and Notification Center.';

  @override
  String get platformTutorialMacosStep3Title =>
      'Turn off Low Power Mode (MacBook)';

  @override
  String get platformTutorialMacosStep3Description =>
      'Open System Settings → Battery → Power Adapter and turn off “Low Power Mode.” This mode restricts background activity.';

  @override
  String get platformTutorialMacosStep4Title => 'Keep the app active';

  @override
  String get platformTutorialMacosStep4Description =>
      'macOS places few restrictions on background apps. For long-running tasks, leave the Stroom window open. Avoid force-quitting the app; closing the window is enough.';

  @override
  String get platformTutorialMacosStep5Title => 'Launch at login (optional)';

  @override
  String get platformTutorialMacosStep5Description =>
      'Open System Settings → General → Login Items and add Stroom so it starts automatically when your computer starts.';

  @override
  String get platformTutorialLinuxStep1Title =>
      'Minimize when closing the window';

  @override
  String get platformTutorialLinuxStep1Description =>
      'By default, closing the window hides Stroom in the system tray (requires a desktop environment with StatusNotifierItem support and libayatana-appindicator3-dev at build time). Restore it from the tray menu using “Show main window.” Do not quit while tasks are running. To exit, use “Exit application completely” on the “Background Optimization” page or choose “Quit Stroom” from the tray menu.';

  @override
  String get platformTutorialLinuxStep2Title => 'Desktop environment settings';

  @override
  String get platformTutorialLinuxStep2Description =>
      'Depending on your desktop environment (GNOME, KDE, XFCE, etc.), open System Settings → Apps, find Stroom, and make sure background activity is not restricted.';

  @override
  String get platformTutorialLinuxStep3Title =>
      'Use a systemd service (optional)';

  @override
  String get platformTutorialLinuxStep3Description =>
      'For long-running background work, create a systemd user service. Create a stroom.service file under ~/.config/systemd/user/ and set ExecStart to the Stroom executable.';

  @override
  String get platformTutorialLinuxStep4Title => 'Disable sleep';

  @override
  String get platformTutorialLinuxStep4Description =>
      'For a server or desktop that needs to run for a long time, set HandleLidSwitch=ignore in /etc/systemd/logind.conf to prevent sleep when the lid closes.';

  @override
  String get platformTutorialLinuxStep5Title => 'Enable autostart';

  @override
  String get platformTutorialLinuxStep5Description =>
      'In GNOME, use Tweaks → Startup Applications → Add Stroom. Or create a stroom.desktop file under ~/.config/autostart/.';

  @override
  String get platformTutorialWebStep1Title => 'Keep the tab open';

  @override
  String get platformTutorialWebStep1Description =>
      'Web browsers do not support background services. Keep the Stroom tab open while tasks run; closing the tab or refreshing the page immediately interrupts them.';

  @override
  String get platformTutorialWebStep2Title =>
      'Prevent the browser from suspending the tab';

  @override
  String get platformTutorialWebStep2Description =>
      'Browsers may freeze inactive background tabs to save resources. Keep the Stroom tab in the foreground while tasks run, or interact with the page periodically to keep it active.';

  @override
  String get browserNavigationFailed =>
      'Page navigation failed; address restored';

  @override
  String get browserAddressHint => 'Enter a web address';

  @override
  String get browserUserScripts => 'User scripts';

  @override
  String get browserSwitchToMobile => 'Switch to mobile view';

  @override
  String get browserSwitchToDesktop => 'Switch to desktop view';

  @override
  String get browserUaSwitchedDesktop => 'Switched to desktop user agent';

  @override
  String get browserUaSwitchedMobile => 'Switched to mobile user agent';

  @override
  String get browserCookieRetentionOnTooltip => 'Cookie persistence (on)';

  @override
  String get browserCookieRetentionOffTooltip => 'Cookie persistence (off)';

  @override
  String get browserCookiePersistenceEnabled => 'Cookie persistence enabled';

  @override
  String get browserCookiePersistenceDisabled => 'Cookie persistence disabled';

  @override
  String get browserSniffPanelHideTooltip => 'Hide sniff panel';

  @override
  String get browserSniffPanelShowTooltip => 'Show sniff panel';

  @override
  String get browserAdd => 'Add';

  @override
  String get browserNoScripts => 'No scripts yet. Tap “Add” to create one.';

  @override
  String get browserUnnamedScript => 'Untitled script';

  @override
  String browserScriptMatchCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count matching rules',
      one: '$count matching rule',
    );
    return '$_temp0';
  }

  @override
  String get browserScriptOriginManual => 'Added manually';

  @override
  String browserScriptVersion(Object version) {
    return '@version $version';
  }

  @override
  String get browserScriptEnabled => 'Enabled';

  @override
  String get browserScriptDisabled => 'Disabled';

  @override
  String get browserScriptRuntimeError =>
      'This script encountered a runtime error. Check its code and page compatibility.';

  @override
  String get browserScriptDelete => 'Delete';

  @override
  String get browserDeleteScriptTitle => 'Delete script?';

  @override
  String get browserDeleteScriptConfirmation =>
      'This script will be removed from this browser. This action cannot be undone.';

  @override
  String get browserEditScript => 'Edit script';

  @override
  String get browserScriptName => 'Script name';

  @override
  String get browserScriptCode => 'Script code (JavaScript)';

  @override
  String get browserAddScriptMethod => 'Choose how to add a script';

  @override
  String get browserImportFromUrl => 'Import from URL';

  @override
  String get browserEnterManually => 'Enter manually';

  @override
  String get browserScriptTrustWarningTitle => 'Only import scripts you trust';

  @override
  String get browserScriptTrustWarning =>
      'Only add scripts you trust, or they may leak data. Scripts can read or modify webpage content.';

  @override
  String get browserContinue => 'Continue';

  @override
  String get browserManualUserscriptLabel => 'Tampermonkey userscript';

  @override
  String get browserScriptImportUrl => 'Script URL';

  @override
  String get browserScriptImportFetch => 'Fetch preview';

  @override
  String get browserScriptPreview => 'Script source preview';

  @override
  String get browserScriptImportInvalidUrl => 'Enter a valid HTTPS URL.';

  @override
  String get browserScriptImportUnsupportedUrl =>
      'Use a Greasy Fork .user.js URL or a GitHub Raw URL.';

  @override
  String get browserScriptImportRedirectedUrl =>
      'The URL redirected to an unsupported or insecure address.';

  @override
  String get browserScriptImportNotScript =>
      'The response is empty or does not appear to be a JavaScript script.';

  @override
  String get browserScriptImportNetworkError =>
      'Could not fetch the script. Check the URL and your connection.';

  @override
  String browserScriptImportHttpError(Object status) {
    return 'The server returned HTTP $status.';
  }

  @override
  String get browserCancel => 'Cancel';

  @override
  String get browserSave => 'Save';

  @override
  String get browserCookiesConfirmClear => 'Confirm clearing';

  @override
  String get browserCookiesConfirmClearAll =>
      'Clear all cookies?\nThis action cannot be undone.';

  @override
  String get browserCookiesClear => 'Clear';

  @override
  String get browserCookiesCancel => 'Cancel';

  @override
  String get browserCookiesClearedAll => 'All cookies cleared';

  @override
  String get browserCookiesClearFailed => 'Could not clear. Try again.';

  @override
  String browserCookiesClearedDomain(Object domain) {
    return 'All cookies for $domain cleared';
  }

  @override
  String browserCookiesClearDomainConfirm(Object domain) {
    return 'Clear all cookies for $domain?';
  }

  @override
  String get browserCookiesPageTitle => 'Browser data management';

  @override
  String get browserCookiesRetentionTitle => 'Keep cookies when exiting';

  @override
  String get browserCookiesRetentionOn =>
      'Enabled — cookies are kept when exiting';

  @override
  String get browserCookiesRetentionOff =>
      'Disabled — cookies are cleared when exiting';

  @override
  String get browserCookiesClearAllTitle => 'Clear all cookies';

  @override
  String get browserCookiesClearAllDescription =>
      'Delete all saved website cookies';

  @override
  String get browserCookiesEmptyTitle => 'No persistent data';

  @override
  String get browserCookiesEmptyDescription =>
      'Use the built-in browser and enable cookie persistence to see saved data here.';

  @override
  String browserCookiesStoredCount(Object count) {
    return 'Stored cookies ($count)';
  }

  @override
  String browserCookiesDomainCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cookies',
      one: '$count cookie',
    );
    return '$_temp0';
  }

  @override
  String get browserCookiesClearDomainTooltip =>
      'Clear all cookies for this domain';

  @override
  String get browserCookiesDeleteOneTooltip => 'Delete this cookie';

  @override
  String get browserCookiesDeletedOne => 'Cookie deleted';

  @override
  String get browserCookiesDeleteFailed => 'Could not delete. Try again.';

  @override
  String get browserCookiesEmptyValue => '(empty value)';

  @override
  String get platformTutorialPageTitle => 'Platform tutorials';

  @override
  String get browserRecoveryOpenPage => 'Open recovery page';

  @override
  String galleryUnsupportedPreview(String format) {
    return 'Preview is not supported for .$format files';
  }

  @override
  String get errorOperationFailed => 'The operation could not be completed.';

  @override
  String get errorOperationFailedTryAgain =>
      'The operation could not be completed. Please try again.';

  @override
  String galleryCameraFailed(String error) {
    return 'Could not take a photo: $error';
  }

  @override
  String get galleryPhotoSaved => 'Photo saved';

  @override
  String galleryUnsupportedImportFormat(String format) {
    return 'Skipped unsupported format: $format';
  }

  @override
  String galleryImportImagesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '# images',
      one: '# image',
    );
    return 'Imported $_temp0';
  }

  @override
  String galleryImportVideosCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '# videos',
      one: '# video',
    );
    return 'Imported $_temp0';
  }

  @override
  String galleryImportFailed(String error) {
    return 'Import failed: $error';
  }

  @override
  String get galleryFileReadFailed => 'Could not read file data';

  @override
  String get galleryExportImageTitle => 'Export image';

  @override
  String get galleryExportVideoTitle => 'Export video';

  @override
  String galleryExportedTo(String path) {
    return 'Exported to: $path';
  }

  @override
  String galleryExportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get galleryChooseExportDirectory => 'Choose export directory';

  @override
  String galleryExportedFilesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '# files',
      one: '# file',
    );
    return 'Exported $_temp0';
  }

  @override
  String get galleryFolderExportTitle => 'Export folder';

  @override
  String get galleryWebFolderExportInfo =>
      'The browser cannot select an export directory. A ZIP file that preserves the folder structure will be downloaded.';

  @override
  String get galleryDownloadZip => 'Download ZIP file';

  @override
  String get galleryExportImageFolderTitle => 'Export image folder';

  @override
  String get galleryExportVideoFolderTitle => 'Export video folder';

  @override
  String get galleryImagePageTitle => 'Gallery';

  @override
  String get galleryVideoPageTitle => 'Videos';

  @override
  String get galleryTakePhoto => 'Take photo';

  @override
  String get galleryRecordVideo => 'Record';

  @override
  String get galleryImport => 'Import';

  @override
  String get galleryExportToLocal => 'Export to local';

  @override
  String get galleryPlayVideo => 'Play';

  @override
  String galleryCopyFailed(String error) {
    return 'Copy failed: $error';
  }

  @override
  String get galleryVideoSaved => 'Video saved';

  @override
  String galleryVideoRecordFailed(String error) {
    return 'Recording failed: $error';
  }

  @override
  String get galleryVideoLoadFailed => 'Could not load video';

  @override
  String get imageEditorSaveImageTitle => 'Save image';

  @override
  String get imageEditorSaveImagePrompt => 'Choose how to save the image:';

  @override
  String get imageEditorOverwrite => 'Overwrite';

  @override
  String get imageEditorSaveAs => 'Save as';

  @override
  String get imageEditorSavePhotoTitle => 'Save photo';

  @override
  String get imageEditorSavePhotoPrompt => 'Save this photo?';

  @override
  String get imageEditorDiscard => 'Discard';

  @override
  String get imageEditorDoneLoading => 'Generating image. Please wait…';

  @override
  String imageEditorQuickTitle(String fileName) {
    return 'Quick edit – $fileName';
  }

  @override
  String get imageEditorNotReady =>
      'The editor is not ready. Please try again in a moment.';

  @override
  String imageEditorProcessingFailed(String error) {
    return 'Could not process image: $error';
  }

  @override
  String get imageEditorLoadFailed => 'Could not load image';

  @override
  String get imageEditorProcessing => 'Processing image. Please wait…';

  @override
  String get imageEditorRotateLeft => 'Rotate left';

  @override
  String get imageEditorRotateRight => 'Rotate right';

  @override
  String get imageEditorFlip => 'Flip';

  @override
  String get imageEditorCrop => 'Crop';

  @override
  String get imageViewerImageSavedAsCopy => 'Image saved as a copy';

  @override
  String get imageViewerImageUpdated => 'Image updated';

  @override
  String imageViewerSaveFailed(String error) {
    return 'Could not save image: $error';
  }

  @override
  String get imageViewerInvalidIndex => 'Invalid image index';

  @override
  String get galleryExportImageArchiveFileName => 'image-export.zip';

  @override
  String get galleryExportVideoArchiveFileName => 'video-export.zip';

  @override
  String get galleryExportImageFolderArchiveFileName =>
      'image-folder-export.zip';

  @override
  String get galleryExportVideoFolderArchiveFileName =>
      'video-folder-export.zip';

  @override
  String get catCatchPageTitle => 'Web Resource Downloader';

  @override
  String get catCatchAddTask => 'Add task';

  @override
  String get catCatchOpenBrowser => 'Built-in browser';

  @override
  String get catCatchEmptyState => 'No download tasks yet';

  @override
  String get catCatchEmptyStateHint =>
      'Tap + in the top right to add a download task';

  @override
  String get catCatchInvalidCapturedUrl => 'The captured URL is invalid';

  @override
  String catCatchCapturedFromBrowser(String url) {
    return 'Captured from browser: $url';
  }

  @override
  String get catCatchEnterValidUrl => 'Enter at least one valid URL';

  @override
  String get catCatchTaskAdded => 'Task added';

  @override
  String catCatchTasksAdded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tasks added',
      one: '$count task added',
    );
    return '$_temp0';
  }

  @override
  String get catCatchViewTaskList => 'View task list';

  @override
  String get catCatchUrlHint => 'Enter a video/audio webpage URL';

  @override
  String get catCatchDeleteTask => 'Delete this task';

  @override
  String get catCatchHour => 'Hours';

  @override
  String get catCatchMinute => 'Minutes';

  @override
  String get catCatchSecond => 'Seconds';

  @override
  String get catCatchDurationPreview => 'Preview: ';

  @override
  String get catCatchDurationFormat => 'hr:min:sec';

  @override
  String get catCatchDurationFilterHint =>
      'Optional: filter video resources by duration. Leave blank to show all resources for selection';

  @override
  String get catCatchVideoSaveTo => 'Save video to';

  @override
  String get catCatchAudioSaveTo => 'Save audio to';

  @override
  String catCatchTaskCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tasks added',
      one: '$count task added',
    );
    return '$_temp0';
  }

  @override
  String get catCatchStartAnalysis => 'Analyze';

  @override
  String get catCatchVideoFolderTitle => 'Video save folder';

  @override
  String get catCatchAudioFolderTitle => 'Audio save folder';

  @override
  String get catCatchRootFolder => 'Root folder';

  @override
  String connectivityTestTitle(String title) {
    return '$title · Connectivity Test';
  }

  @override
  String get connectivityTestJsonLabel => 'Test content (JSON)';

  @override
  String get connectivityTestJsonHelp =>
      'You can run or save changes directly. MCP uses read-only tools/list; search tools can change query/count; Todo is read-only by default.';

  @override
  String connectivityTestSaveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String get connectivityTestSaved => 'Test content saved';

  @override
  String get connectivityTestClose => 'Close';

  @override
  String get connectivityTestSaveContent => 'Save Content';

  @override
  String get connectivityTestTesting => 'Testing…';

  @override
  String get connectivityTestRun => 'Run Test';

  @override
  String get connectivityTestFailedSummary => 'Test could not be completed';

  @override
  String connectivityTestDurationSeconds(String seconds) {
    return '$seconds sec';
  }

  @override
  String connectivityTestDurationMilliseconds(int milliseconds) {
    return '$milliseconds ms';
  }

  @override
  String get messageSearchTitle => 'Search Messages';

  @override
  String get messageSearchHint => 'Search messages across all conversations...';

  @override
  String get messageSearchInitialState =>
      'Type a keyword to search messages in all conversations';

  @override
  String get messageSearchEmptyState => 'No matching messages found';

  @override
  String get messageSearchNewConversation => 'New conversation';

  @override
  String messageSearchMatchCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count matches',
      one: '$count match',
    );
    return '$_temp0';
  }

  @override
  String get filesTabText => 'Text';

  @override
  String get filesTabAudio => 'Audio';

  @override
  String get filesTabImages => 'Images';

  @override
  String get filesTabVideos => 'Videos';

  @override
  String get filesReorderTabs => 'Reorder Tabs';

  @override
  String get filesReorderCancel => 'Cancel';

  @override
  String get filesReorderDone => 'Done';

  @override
  String get bgTaskCancelled => 'Canceled';

  @override
  String bgTaskAsrError(String details) {
    return 'Speech transcription failed: $details';
  }

  @override
  String bgTaskAsrSaveError(String details) {
    return 'Saving speech transcription failed: $details';
  }

  @override
  String bgTaskOcrRequestSizeExceeded(int encodedBytes, int budgetBytes) {
    return 'OCR request JSON size is $encodedBytes bytes, exceeding the configured limit of $budgetBytes bytes.';
  }

  @override
  String bgTaskOcrError(String details) {
    return 'OCR failed: $details';
  }

  @override
  String bgTaskOcrSaveError(String details) {
    return 'Saving OCR results failed: $details';
  }

  @override
  String bgTaskOcrIncompleteError(String details) {
    return 'OCR result is incomplete: $details';
  }

  @override
  String get bgTaskOcrIncompleteFallback => 'Some OCR pages were not completed';

  @override
  String bgTaskProgressMetrics(
    String phaseElapsedMs,
    String completedRequests,
    String completedChunks,
    String chunkCount,
  ) {
    return ' · phase $phaseElapsedMs ms · $completedRequests requests · $completedChunks/$chunkCount chunks completed';
  }

  @override
  String bgTaskAsrUploadProgress(
    String chunk,
    String percent,
    String bytes,
    String metrics,
  ) {
    return 'Uploading audio$chunk $percent% · $bytes bytes$metrics';
  }

  @override
  String bgTaskAsrUploadChunk(String chunk, String metrics) {
    return 'Uploading audio$chunk$metrics';
  }

  @override
  String bgTaskAsrChunk(String index, String count) {
    return ' (chunk $index/$count)';
  }

  @override
  String bgTaskAsrTranscribing(String metrics) {
    return 'Transcribing$metrics';
  }

  @override
  String bgTaskAsrTranscribingChunk(
    String index,
    String count,
    String metrics,
  ) {
    return 'Transcribing (chunk $index/$count)$metrics';
  }

  @override
  String bgTaskAsrReceivingChunk(String index, String count, String metrics) {
    return 'Transcribing (receiving chunk $index/$count)$metrics';
  }

  @override
  String bgTaskAsrReceiveProgress(String percent, String metrics) {
    return 'Receiving result $percent%$metrics';
  }

  @override
  String get bgTaskAsrReceive => 'Receiving result';

  @override
  String bgTaskAsrCompletedChunks(String index, String count, String metrics) {
    return 'Transcribing ($index/$count chunks completed)$metrics';
  }

  @override
  String bgTaskAsrChunkReturned(String index, String count, String metrics) {
    return 'Transcribing (chunk $index/$count returned)$metrics';
  }

  @override
  String bgTaskOcrUploadPageProgress(
    String index,
    String total,
    String percent,
  ) {
    return 'Image $index/$total $percent%';
  }

  @override
  String bgTaskOcrUploadPagesProgress(String details) {
    return 'Uploading $details';
  }

  @override
  String bgTaskOcrUploadProgress(String percent) {
    return 'Uploading images $percent%';
  }

  @override
  String bgTaskAsrCheckpointUncertain(String details) {
    return 'ASR recovery checkpoint could not be saved; the request outcome is uncertain and the task was stopped: $details';
  }

  @override
  String bgTaskAsrCheckpointNotSent(String details) {
    return 'ASR recovery checkpoint could not be saved; this chunk was not sent and can be retried after fixing local storage: $details';
  }

  @override
  String bgTaskAsrCheckpointCancelled(String details) {
    return 'ASR chunk state could not be saved before cancellation; this chunk outcome remains uncertain: $details';
  }

  @override
  String bgTaskAsrRetryAudioSaveError(String details) {
    return 'Could not save ASR retry audio; the task was not sent: $details';
  }

  @override
  String get bgTaskAsrBatchAudioSaveError =>
      'Another audio file could not be saved; sending was canceled';

  @override
  String bgTaskOcrResultIncomplete(String finishReason) {
    return 'OCR returned an incomplete result (finish_reason=$finishReason)';
  }

  @override
  String ocrResultPageHeading(String index) {
    return 'Image $index';
  }

  @override
  String ocrResultPageHeadingWithName(String index, String name) {
    return 'Image $index: $name';
  }

  @override
  String get ocrPartialResultSuffix => ' (partial result)';

  @override
  String bgTaskOcrPagesIncomplete(String details) {
    return 'Some images were not fully recognized: $details';
  }

  @override
  String bgTaskOcrPageIncomplete(String index) {
    return 'Image $index: incomplete result';
  }

  @override
  String bgTaskOcrPageFailed(String index) {
    return 'Image $index: recognition failed';
  }

  @override
  String get bgTaskOcrPageFailureSeparator => '; ';

  @override
  String get bgTaskInterruptedOnRestart => 'Interrupted when the app restarted';

  @override
  String get bgTaskOcrErrorDetailsHidden => 'OCR error details were hidden';

  @override
  String get bgTaskErrorDetailsHidden => 'Error details were hidden';

  @override
  String get notificationBannerTaskCompletedHeading => 'Task completed';

  @override
  String get notificationBannerTaskFailedHeading => 'Task failed';

  @override
  String notificationTaskCompletedTitle(String typeLabel) {
    return 'Task completed: $typeLabel';
  }

  @override
  String notificationTaskFailedTitle(String typeLabel) {
    return 'Task failed: $typeLabel';
  }

  @override
  String notificationTaskCompletedBody(String title) {
    return '$title completed';
  }

  @override
  String notificationTaskFailedBody(String title, String error) {
    return '$title failed: $error';
  }

  @override
  String notificationGroupSummary(
    String typeLabel,
    int completedCount,
    int failedCount,
  ) {
    return '$typeLabel: $completedCount completed, $failedCount failed';
  }

  @override
  String get notificationSystemTypeTask => 'Task';

  @override
  String get notificationSystemTypeSynthesis => 'Synthesis';

  @override
  String get notificationSystemTypeDownload => 'Download';

  @override
  String get notificationSystemTypeFlow => 'Flow';

  @override
  String get notificationSystemTypeConversation => 'Conversation';

  @override
  String get notificationSystemTypeUnknown => 'Task';

  @override
  String get notificationTaskFlowInterrupted =>
      'This flow was interrupted and needs manual recovery.';

  @override
  String get notificationUnknownError => 'Unknown error';

  @override
  String get desktopTrayTooltip => 'Stroom is running in the background';

  @override
  String get desktopTrayOpen => 'Open Stroom';

  @override
  String get desktopTrayShowMainWindow => 'Show Main Window';

  @override
  String get desktopTrayQuitStroom => 'Quit Stroom';

  @override
  String get providerPresetExaDescription =>
      'Search the web, extract page content, and support in-depth research through Exa MCP, with semantic and keyword search.';

  @override
  String get providerPresetExaApiKeyHint =>
      'Get an API key from the Exa website.';

  @override
  String get providerPresetTavilyDescription =>
      'An AI-native search engine for real-time web search optimized for large language models.';

  @override
  String get providerPresetTavilyApiKeyHint =>
      'Get an API key from Tavily. It supports ?tavilyApiKey= or an Authorization: Bearer header.';

  @override
  String get providerPresetJinaDescription =>
      'A multimodal AI service for extracting web content, generating embeddings, and retrieving search results.';

  @override
  String get providerPresetJinaApiKeyHint =>
      'Get a Jina AI API key (Bearer token) from its website.';

  @override
  String get providerPresetFirecrawlDescription =>
      'A web crawling and extraction service that turns pages into clean Markdown or structured data.';

  @override
  String get providerPresetFirecrawlApiKeyHint =>
      'Get a Firecrawl API key, or try it without a key with the free tier limits.';

  @override
  String get providerPresetZhipuDescription =>
      'Zhipu AI’s web reader MCP service for fetching and understanding web pages.';

  @override
  String get providerPresetZhipuApiKeyHint =>
      'Get an API key (Bearer token) from the Zhipu AI Open Platform.';

  @override
  String get providerPresetBraveSearchDescription =>
      'A privacy-focused independent search engine with high-quality web results.';

  @override
  String get providerPresetBraveSearchApiKeyHint =>
      'Get an API key from the Brave Search website.';

  @override
  String get providerPresetBochaDescription =>
      'Bocha AI web search provides intelligent search results for Chinese-language pages.';

  @override
  String get providerPresetBochaApiKeyHint =>
      'Get an API key (Bearer token) from the Bocha AI Open Platform.';

  @override
  String get providerPresetQueritDescription =>
      'Querit AI search offers intelligent search and content discovery.';

  @override
  String get providerPresetQueritApiKeyHint =>
      'Get an API key (Bearer token) from the Querit website.';

  @override
  String get providerPresetSearxngDescription =>
      'A self-hosted metasearch engine that aggregates search sources with a focus on privacy.';

  @override
  String get providerPresetSearxngApiKeyHint =>
      'Set your SearXNG instance URL (for example, http://your-instance:8080); an API key is optional.';

  @override
  String ttsErrorSynthesisFailed(String details) {
    return 'TTS synthesis failed: $details';
  }

  @override
  String ttsErrorOriginalError(String details) {
    return '\nOriginal error: $details';
  }

  @override
  String get ttsErrorNetworkConnectionTimeout =>
      'Network connection timed out. Check your network or API address.';

  @override
  String get ttsErrorServerResponseTimeout =>
      'The server response timed out. Try again later.';

  @override
  String ttsErrorConnectionFailed(String details) {
    return 'Unable to connect to the server ($details)';
  }

  @override
  String ttsErrorWebConnectionGuidance(String details) {
    return 'Unable to connect to the server. Common causes in the web app: CORS restrictions or an incorrect API address. $details';
  }

  @override
  String ttsErrorApiResponse(String body, String status) {
    return 'API returned an error (HTTP $status$body)';
  }

  @override
  String ttsErrorConnectTimeout(String details) {
    return 'Connection timed out. Check your network$details';
  }

  @override
  String ttsErrorReceiveTimeout(String details) {
    return 'Receive timed out; the server is responding slowly$details';
  }

  @override
  String ttsErrorInvalidApiKey(String body, String details, String status) {
    return 'API key is invalid or permission denied (HTTP $status): $body$details';
  }

  @override
  String ttsErrorTooManyRequests(String details, String status) {
    return 'Too many requests; try again later (HTTP $status)$details';
  }

  @override
  String ttsErrorEndpointNotFound(String body, String details, String status) {
    return 'API endpoint not found (HTTP $status): $body\nCheck that the API base URL is correct$details';
  }

  @override
  String ttsErrorServerInternal(String body, String details, String status) {
    return 'Internal server error (HTTP $status): $body$details';
  }

  @override
  String ttsErrorServerResponse(String body, String details, String status) {
    return 'Server returned an error (HTTP $status): $body$details';
  }

  @override
  String ttsErrorRequestCancelled(String details) {
    return 'Request cancelled$details';
  }

  @override
  String ttsErrorWebNetworkGuidance(String details) {
    return 'Unable to connect to the server. Common causes in the web app: CORS restrictions or an incorrect API address. Check that the provider API address is correct and that the server allows cross-origin requests.$details';
  }

  @override
  String ttsErrorNetwork(String details) {
    return 'Network error: $details';
  }

  @override
  String get ttsErrorUnknownNetwork => 'Unknown network error';

  @override
  String get ttsErrorNoResponseBody => 'No response body';

  @override
  String ttsErrorStreamingSynthesisFailed(String details) {
    return 'Streaming synthesis failed: $details';
  }

  @override
  String get mermaidEditorTitle => 'Mermaid Chart Editor';

  @override
  String get mermaidEditorModeEdit => 'Edit';

  @override
  String get mermaidEditorModeSplit => 'Edit + Preview';

  @override
  String get mermaidEditorModePreview => 'Preview';

  @override
  String get mermaidEditorSwitchViewMode => 'Switch view mode';

  @override
  String get mermaidEditorSaveToTextStorage => 'Save to Text Storage';

  @override
  String get mermaidEditorEmptyChart =>
      'Chart content is empty and cannot be saved';

  @override
  String get mermaidEditorSaveChartTitle => 'Save chart';

  @override
  String get mermaidEditorSaveFolderGuidance =>
      'Choose or create a folder to save the .mmd chart file';

  @override
  String get mermaidEditorFileNameHint =>
      'Enter a filename (.mmd added automatically)';

  @override
  String get mermaidEditorEmptyFileName => 'Filename cannot be empty';

  @override
  String mermaidEditorSavedToTextStorage(String path) {
    return 'Saved to text storage: $path';
  }

  @override
  String mermaidEditorSaveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String get mermaidEditorSwapPreviewAndEditor =>
      'Swap preview and editor panels';

  @override
  String get mermaidEditorCodeLabel => 'Mermaid code';

  @override
  String get mermaidEditorCodeHint => 'Enter Mermaid code...';

  @override
  String get mermaidEditorSplitCodeLabel => 'Code';

  @override
  String sseConnectionFailedWithStatus(int statusCode, String statusText) {
    return 'SSE connection failed (HTTP $statusCode: $statusText)';
  }

  @override
  String sseConnectionFailedWithoutStatusText(int statusCode) {
    return 'SSE connection failed (HTTP $statusCode)';
  }

  @override
  String get sseConnectionUnavailable =>
      'SSE connection failed: unable to connect to server';

  @override
  String sseHttpRequestFailed(int statusCode, String statusText) {
    return 'HTTP request failed (HTTP $statusCode: $statusText)';
  }

  @override
  String get sseRequestFailed => 'Request failed';

  @override
  String get sseNetworkRequestFailed => 'Network request failed';

  @override
  String sseNetworkRequestFailedWithStatus(int statusCode, String statusText) {
    return 'Network request failed (HTTP $statusCode: $statusText)';
  }

  @override
  String sseNetworkRequestFailedWithoutStatusText(int statusCode) {
    return 'Network request failed (HTTP $statusCode)';
  }

  @override
  String get sseNetworkConnectionUnavailable =>
      'Network request failed: unable to connect to server';

  @override
  String get sseRequestCancelled => 'Request cancelled';

  @override
  String get startupSafetyTitle => 'Data safety protection';

  @override
  String get startupSafetyExportButton => 'Export data';

  @override
  String get startupSafetyExitButton => 'Exit app';

  @override
  String get startupSafetyUpdateButton => 'Update app';

  @override
  String get startupSafetyRollbackButton => 'Return to previous version';

  @override
  String get startupSafetyRollbackNoCandidate =>
      'No direct installer was found for the recorded version. Export your data and install that version manually.';

  @override
  String get startupSafetyRollbackRecommended =>
      'Recommended version recorded before the failed update';

  @override
  String get startupSafetyRollbackReleaseNotes => 'Release notes';

  @override
  String get startupSafetyRollbackNoReleaseNotes =>
      'No release notes are available.';

  @override
  String get startupSafetyRollbackConfirmTitle => 'Confirm version recovery';

  @override
  String startupSafetyRollbackConfirmMessage(String version) {
    return 'This will download and open version $version. Export your data first. The operating system may refuse to install an older build. Stroom will not bypass installer restrictions.';
  }

  @override
  String get startupSafetyRollbackContinue => 'Continue';

  @override
  String get startupSafetyUpdateAttemptUnavailable =>
      'The update attempt could not be recorded, so the installer was not started. Check storage permissions and try again.';

  @override
  String get startupSafetyCheckingUpdates => 'Checking for updates...';

  @override
  String get startupSafetyUpToDate => 'You\'re up to date';

  @override
  String startupSafetyNewerDataVersion(String version) {
    return 'This data was created by a newer version of the app ($version).\n\nThis app version cannot safely read the data. Install the latest version to continue. Your data has not been changed.';
  }

  @override
  String get startupSafetyStatusUnreadable =>
      'The data safety status could not be confirmed (the status marker could not be read or was invalid).\n\nTo avoid overwriting a possible frozen state, startup has been blocked without repairing data or migrating formats. First export your data file, then exit the app, repair the status marker, and try again.';

  @override
  String startupSafetyMigrationFailedNoChanges(String part) {
    return 'Data format migration failed ($part).\n\nTo protect your data, no changes were made. Return to the previous app version, or wait for a fixed version before upgrading.';
  }

  @override
  String startupSafetyMigrationFailedRestored(String part) {
    return 'Data format migration failed ($part).\n\nYour data was restored to its pre-migration state. To protect it, return to the previous app version, or wait for a fixed version before upgrading.';
  }

  @override
  String get startupSafetyDataCorrupted =>
      'Data is damaged and could not be repaired automatically.\n\nThe app has been frozen to prevent further damage. Export your data file, then import it manually or reinstall.';

  @override
  String get startupSafetyPreferencesUnavailable =>
      'The app could not read preferences required for startup checks, so startup has been blocked to protect your data.\n\nCheck storage space or permissions, then reopen the app.';

  @override
  String get startupSafetyValidationUnavailable =>
      'The app could not complete its startup data-safety check, so startup has been blocked to protect your data.\n\nCheck browser settings, then reopen the app.';

  @override
  String startupSafetyCheckFailed(String detail) {
    return 'Startup check failed: $detail';
  }

  @override
  String get startupSafetyStatusUnreadableAfterChecks =>
      'The data safety status could not be confirmed after startup checks (the status marker could not be read or was invalid).\n\nStartup has stopped to avoid making further data changes. Export your data file, exit the app, repair the status marker, and try again.';

  @override
  String get catCatchConnectionTimeout =>
      'Connection timed out. Check your network or server status.';

  @override
  String get catCatchSendTimeout => 'The request timed out while sending.';

  @override
  String get catCatchReceiveTimeout =>
      'The response timed out because the server is taking too long.';

  @override
  String get catCatchCannotConnect => 'Could not connect to the server.';

  @override
  String get catCatchConnectionError =>
      'Could not connect to the server. Check that the URL is correct.';

  @override
  String get catCatchBadCertificate =>
      'The server certificate could not be verified.';

  @override
  String catCatchBadResponse(int statusCode) {
    return 'The server returned an error (HTTP $statusCode)';
  }

  @override
  String get catCatchRequestCancelled => 'The request was cancelled.';

  @override
  String catCatchNetworkError(String message) {
    return 'Network error: $message';
  }

  @override
  String get catCatchUnknownError => 'Unknown error';

  @override
  String catCatchOriginalError(String message) {
    return 'Original error: $message';
  }

  @override
  String get catCatchWebDownloadHint =>
      'Web browsers cannot download media files directly.';

  @override
  String get catCatchWebInstallExtension =>
      'Install the CatCatch browser extension and try again.';

  @override
  String get catCatchWebAuthorAttribution =>
      'Author: 笨笨猫 (xifangczy). Free and open source.';

  @override
  String get catCatchWebOfficialWarning =>
      'Make sure it is the author’s version; avoid paid or imitation versions.';

  @override
  String get catCatchWebGitHubAddress =>
      'GitHub: https://github.com/xifangczy/cat-catch';

  @override
  String get catCatchLoginRequired =>
      'This feature requires a signed-in account. Sign in using the browser in the top-right corner.';

  @override
  String get catCatchNoUsableMedia =>
      'No usable media resource was found. Check the URL and make sure the website is reachable.';

  @override
  String get catCatchRedownloadFileMissing =>
      'The download failed because the downloaded file is missing.';

  @override
  String get catCatchRedownloadPathEmpty =>
      'The download failed because the downloaded file path is empty.';

  @override
  String get catCatchWebBrowserRequired =>
      'This page cannot expose its resources without a browser environment. Try using the feature on mobile or desktop, or paste a direct video or audio file URL.';

  @override
  String get catCatchPlaylistNoSegments =>
      'The playlist has no downloadable segments.';

  @override
  String get catCatchDownloadedSourceMissing =>
      'The downloaded source file is missing. Please download it again.';

  @override
  String get appLogPageTitle => 'Application logs';

  @override
  String get appLogRefresh => 'Refresh';

  @override
  String get appLogCleanupOldLogs => 'Clean up old logs';

  @override
  String get appLogCleanupDone => 'Old logs were cleaned up';

  @override
  String appLogRetentionNotice(int days) {
    return 'Log retention: Only the most recent $days days are kept. Logs older than $days days are cleaned automatically.';
  }

  @override
  String get appLogWebUnsupported => 'Local logs are not supported on web';

  @override
  String get appLogNoFiles => 'No log files yet';

  @override
  String appLogAutoRefresh(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Refreshing automatically (attempts $count)...',
      one: 'Refreshing automatically (attempt $count)...',
    );
    return '$_temp0';
  }

  @override
  String get appLogWillBeCreated =>
      'Logs are generated while the app is running';

  @override
  String get appLogExport => 'Export';

  @override
  String get appLogDelete => 'Delete';

  @override
  String get appLogDeleteUnconfirmed => 'Deletion could not be confirmed.';

  @override
  String get appLogConfirmDeleteTitle => 'Confirm deletion';

  @override
  String appLogConfirmDeleteMessage(String fileName) {
    return 'Delete log file \"$fileName\"?';
  }

  @override
  String get appLogCancel => 'Cancel';

  @override
  String appLogLoadFilesError(Object error) {
    return 'Failed to load log file list: $error';
  }

  @override
  String appLogReadFileUnreadable(String fileName) {
    return 'Log file \"$fileName\" exists but could not be read; it may be corrupted';
  }

  @override
  String appLogReadFileMissing(String fileName) {
    return 'Log file \"$fileName\" was not found; it may have been cleaned up';
  }

  @override
  String appLogReadFileError(Object error) {
    return 'Failed to read log file: $error';
  }

  @override
  String appLogDeleteDone(String fileName) {
    return 'Deleted: $fileName';
  }

  @override
  String appLogDeleteError(Object error) {
    return 'Delete failed: $error';
  }

  @override
  String appLogExportMissing(String fileName) {
    return 'Log file \"$fileName\" was not found';
  }

  @override
  String appLogPathCopied(String filePath) {
    return 'Path copied: $filePath';
  }

  @override
  String appLogExportError(Object error) {
    return 'Export failed: $error';
  }

  @override
  String appLogLineCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lines',
      one: '$count line',
    );
    return '$_temp0';
  }

  @override
  String get appLogCopyAll => 'Copy all';

  @override
  String get appLogStructuredView => 'Structured view';

  @override
  String get appLogRawView => 'Raw view';

  @override
  String appLogCopyError(Object error) {
    return 'Copy failed: $error';
  }

  @override
  String get appLogCopyDone => 'Copied all log content';

  @override
  String get appLogSettings => 'Log settings';

  @override
  String get appLogSettingsTitle => 'Application log settings';

  @override
  String appLogStorageUsage(int count, String size) {
    return '$count files · $size used';
  }

  @override
  String get appLogRetentionDays => 'Keep logs for';

  @override
  String appLogDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '# days',
      one: '# day',
    );
    return '$_temp0';
  }

  @override
  String get appLogMinimumLevel => 'Minimum detail level';

  @override
  String get appLogStorageLimit => 'Maximum log storage';

  @override
  String get appLogUnlimited => 'Unlimited';

  @override
  String get appLogSettingsHelp =>
      'Older logs and logs over the storage limit are removed automatically. The current hourly file is kept.';

  @override
  String get appLogSettingsSaved => 'Log settings saved';

  @override
  String appLogSettingsError(Object error) {
    return 'Could not save log settings: $error';
  }

  @override
  String get appLogSave => 'Save';

  @override
  String get appLogLevelDebug => 'Debug · most detail';

  @override
  String get appLogLevelInfo => 'Info';

  @override
  String get appLogLevelWarning => 'Warning';

  @override
  String get appLogLevelError => 'Error';

  @override
  String get appLogFilter => 'Filter log entries';

  @override
  String get appLogSearch => 'Keyword';

  @override
  String get appLogSource => 'Source';

  @override
  String get appLogLevel => 'Level';

  @override
  String get appLogAnyLevel => 'Any level';

  @override
  String get appLogFromTime => 'From';

  @override
  String get appLogUntilTime => 'Until';

  @override
  String get appLogClearFilters => 'Clear filters';

  @override
  String get appLogNoMatches => 'No entries match these filters';

  @override
  String appLogFilteredLineCount(int visible, int total) {
    return '$visible of $total lines';
  }

  @override
  String get iosContinuedTaskTitle => 'Background task';

  @override
  String get mermaidCatalogTypeFlowchart => 'Flowchart';

  @override
  String get mermaidCatalogDescriptionFlowchart =>
      'Flowchart — show steps, branches, and loops';

  @override
  String get mermaidCatalogTypeSequenceDiagram => 'Sequence diagram';

  @override
  String get mermaidCatalogDescriptionSequenceDiagram =>
      'Sequence diagram — show interactions between participants';

  @override
  String get mermaidCatalogTypeClassDiagram => 'Class diagram';

  @override
  String get mermaidCatalogDescriptionClassDiagram =>
      'Class diagram — show relationships between class attributes and methods';

  @override
  String get mermaidCatalogTypeStateDiagram => 'State diagram';

  @override
  String get mermaidCatalogDescriptionStateDiagram =>
      'State diagram — show state transitions';

  @override
  String get mermaidCatalogTypeErDiagram => 'ER diagram';

  @override
  String get mermaidCatalogDescriptionErDiagram =>
      'ER diagram — show entity relationships';

  @override
  String get mermaidCatalogTypeGantt => 'Gantt chart';

  @override
  String get mermaidCatalogDescriptionGantt =>
      'Gantt chart — show a project timeline';

  @override
  String get mermaidCatalogTypePie => 'Pie chart';

  @override
  String get mermaidCatalogDescriptionPie =>
      'Pie chart — show proportional data';

  @override
  String get mermaidCatalogTypeJourney => 'User journey';

  @override
  String get mermaidCatalogDescriptionJourney =>
      'User journey — show a user experience flow';

  @override
  String get mermaidCatalogTypeGitGraph => 'Git graph';

  @override
  String get mermaidCatalogDescriptionGitGraph =>
      'Git graph — show branches and commits';

  @override
  String get mermaidCatalogTypeMindmap => 'Mind map';

  @override
  String get mermaidCatalogDescriptionMindmap => 'Mind map — show a hierarchy';

  @override
  String get mermaidCatalogTypeTimeline => 'Timeline';

  @override
  String get mermaidCatalogDescriptionTimeline =>
      'Timeline — show events in chronological order';

  @override
  String get mermaidCatalogTypeBlock => 'Block diagram';

  @override
  String get mermaidCatalogDescriptionBlock =>
      'Block diagram — show block layout and relationships';

  @override
  String get mermaidCatalogTypeRequirement => 'Requirement diagram';

  @override
  String get mermaidCatalogDescriptionRequirement =>
      'Requirement diagram — show requirements and implementation relationships';

  @override
  String get mermaidCatalogTemplateFlowchart =>
      'graph TD\n  A[Start]\n  B[Process step]\n  C<MERMAID_OPEN_BRACE>Condition<MERMAID_CLOSE_BRACE>\n  D[End]\n\n  A --> B\n  B --> C\n  C -->|Yes| D\n  C -->|No| B';

  @override
  String get mermaidCatalogTemplateSequenceDiagram =>
      'sequenceDiagram\n  participant \"User\" as 用户\n  participant \"System\" as 系统\n  participant \"Database\" as 数据库\n\n  用户->>系统: Send request\n  系统->>数据库: Query data\n  数据库-->>系统: Return result\n  系统-->>用户: Show result';

  @override
  String get mermaidCatalogTemplateClassDiagram =>
      'classDiagram\n  class Person <MERMAID_OPEN_BRACE>\n    +String name\n    +int age\n    +getName() String\n    +setName(String name) void\n  <MERMAID_CLOSE_BRACE>\n  class Student <MERMAID_OPEN_BRACE>\n    +String studentId\n    +study() void\n  <MERMAID_CLOSE_BRACE>\n  class Teacher <MERMAID_OPEN_BRACE>\n    +String teacherId\n    +teach() void\n  <MERMAID_CLOSE_BRACE>\n  Student --|> Person\n  Teacher --|> Person';

  @override
  String get mermaidCatalogTemplateStateDiagram =>
      'stateDiagram-v2\n  state \"Pending\" as 待处理\n  state \"Processing\" as 处理中\n  state \"Completed\" as 已完成\n  state \"Failed\" as 失败\n  [*] --> 待处理\n  待处理 --> 处理中\n  处理中 --> 已完成\n  处理中 --> 失败\n  失败 --> 待处理\n  已完成 --> [*]';

  @override
  String get mermaidCatalogTemplateErDiagram =>
      'erDiagram\n  CUSTOMER ||--o<MERMAID_OPEN_BRACE> ORDER : places\n  ORDER ||--|<MERMAID_OPEN_BRACE> ORDER_ITEM : contains\n  PRODUCT ||--o<MERMAID_OPEN_BRACE> ORDER_ITEM : includes\n  CUSTOMER <MERMAID_OPEN_BRACE>\n    int id PK\n    string name\n    string email\n  <MERMAID_CLOSE_BRACE>\n  ORDER <MERMAID_OPEN_BRACE>\n    int id PK\n    int customer_id FK\n    date order_date\n  <MERMAID_CLOSE_BRACE>\n  PRODUCT <MERMAID_OPEN_BRACE>\n    int id PK\n    string name\n    float price\n  <MERMAID_CLOSE_BRACE>';

  @override
  String get mermaidCatalogTemplateGantt =>
      'gantt\n  title Project Gantt chart\n  dateFormat  YYYY-MM-DD\n  axisFormat  %m/%d\n\n  section Requirements\n  Requirements analysis :a1, 2024-01-01, 14d\n  Prototype design     :a2, after a1, 10d\n\n  section Development\n  Frontend development  :b1, after a2, 20d\n  Backend development  :b2, after a2, 20d\n  API integration      :b3, after b1, 7d\n\n  section Testing\n  Feature testing      :c1, after b3, 10d\n  Deployment           :c2, after c1, 3d';

  @override
  String get mermaidCatalogTemplatePie =>
      'pie showData\n  title Data distribution\n  \"Category A\" : 40\n  \"Category B\" : 25\n  \"Category C\" : 20\n  \"Category D\" : 15';

  @override
  String get mermaidCatalogTemplateJourney =>
      'journey\n  title User registration\n  section Sign-up\n    Open sign-up page: 5: User\n    Enter information: 3: User\n    Submit request: 4: User\n  section Verification\n    Receive code: 3: System\n    Enter code: 4: User\n    Verification succeeds: 5: System, User';

  @override
  String get mermaidCatalogTemplateGitGraph =>
      'gitGraph\n  commit id: \"初始提交\"\n  commit id: \"添加功能A\"\n  branch develop\n  checkout develop\n  commit id: \"开发新功能\"\n  commit id: \"修复bug\"\n  checkout main\n  merge develop\n  commit id: \"发布v1.0\"';

  @override
  String get mermaidCatalogTemplateMindmap =>
      'mindmap\n  root((Project management))\n    Requirements\n      Functional\n      Non-functional\n    Development\n      Frontend\n      Backend\n    Testing\n      Unit tests\n      Integration tests\n    Deployment\n      Test environment\n      Production environment';

  @override
  String get mermaidCatalogTemplateTimeline =>
      'timeline\n  title Project milestones\n  2024-Q1 : Requirements research : Plan confirmed\n  2024-Q2 : Development : Features implemented\n  2024-Q3 : Testing : Bug fixes : Performance tuning\n  2024-Q4 : Deployment : Operations and maintenance';

  @override
  String get mermaidCatalogTemplateBlock =>
      'block-beta\n  columns 3\n  A[\"Requirements\"] B[\"Development\"] C[\"Testing\"]\n  D[\"Deployment\"] E[\"Operations\"] F[\"Monitoring\"]\n  A --> B\n  B --> C\n  C --> D\n  D --> E\n  E --> F';

  @override
  String get mermaidCatalogTemplateRequirement =>
      'requirementDiagram\n  requirement 用户登录 <MERMAID_OPEN_BRACE>\n    id: 1\n    text: A user can sign in with an account and password\n    risk: medium\n    verifyMethod: test\n  <MERMAID_CLOSE_BRACE>\n  element 登录页面 <MERMAID_OPEN_BRACE>\n    type: UI\n  <MERMAID_CLOSE_BRACE>\n  element 认证服务 <MERMAID_OPEN_BRACE>\n    type: Service\n  <MERMAID_CLOSE_BRACE>\n  登录页面 - satisfies -> 用户登录\n  认证服务 - verifies -> 用户登录';

  @override
  String get mermaidCatalogDefaultFileName => 'My chart';

  @override
  String get mermaidCatalogActionAddNode => 'Add node';

  @override
  String get mermaidCatalogActionAddDecision => 'Add decision';

  @override
  String get mermaidCatalogActionAddEdge => 'Add edge';

  @override
  String get mermaidCatalogActionAddSubgraph => 'Add subgraph';

  @override
  String get mermaidCatalogActionAddParticipant => 'Add participant';

  @override
  String get mermaidCatalogActionAddRequest => 'Add request';

  @override
  String get mermaidCatalogActionAddResponse => 'Add response';

  @override
  String get mermaidCatalogActionAddNote => 'Add note';

  @override
  String get mermaidCatalogActionAddClass => 'Add class';

  @override
  String get mermaidCatalogActionAddInheritance => 'Add inheritance';

  @override
  String get mermaidCatalogActionAddRelationship => 'Add relationship';

  @override
  String get mermaidCatalogActionAddAggregation => 'Add aggregation';

  @override
  String get mermaidCatalogActionAddState => 'Add state';

  @override
  String get mermaidCatalogActionAddTransition => 'Add transition';

  @override
  String get mermaidCatalogActionAddStart => 'Add start';

  @override
  String get mermaidCatalogActionAddEnd => 'Add end';

  @override
  String get mermaidCatalogActionAddEntity => 'Add entity';

  @override
  String get mermaidCatalogActionAddOneToMany => 'Add one-to-many';

  @override
  String get mermaidCatalogActionAddManyToMany => 'Add many-to-many';

  @override
  String get mermaidCatalogActionAddOneToOne => 'Add one-to-one';

  @override
  String get mermaidCatalogActionAddPhase => 'Add phase';

  @override
  String get mermaidCatalogActionAddTask => 'Add task';

  @override
  String get mermaidCatalogActionAddDependentTask => 'Add dependent task';

  @override
  String get mermaidCatalogActionAddMilestone => 'Add milestone';

  @override
  String get mermaidCatalogActionAddCategory => 'Add category';

  @override
  String get mermaidCatalogActionAddTitle => 'Add title';

  @override
  String get mermaidCatalogActionAddSystemTask => 'Add system task';

  @override
  String get mermaidCatalogActionAddMultiPersonTask => 'Add multi-person task';

  @override
  String get mermaidCatalogActionAddCommit => 'Add commit';

  @override
  String get mermaidCatalogActionCreateBranch => 'Create branch';

  @override
  String get mermaidCatalogActionSwitchBranch => 'Switch branch';

  @override
  String get mermaidCatalogActionMergeBranch => 'Merge branch';

  @override
  String get mermaidCatalogActionAddBranch => 'Add branch';

  @override
  String get mermaidCatalogActionAddChildBranch => 'Add child branch';

  @override
  String get mermaidCatalogActionAddTopic => 'Add topic';

  @override
  String get mermaidCatalogActionAddPeriod => 'Add period';

  @override
  String get mermaidCatalogActionAddBlock => 'Add block';

  @override
  String get mermaidCatalogActionAddColumns => 'Add columns';

  @override
  String get mermaidCatalogActionAddConnection => 'Add connection';

  @override
  String get mermaidCatalogActionAddChildBlock => 'Add child block';

  @override
  String get mermaidCatalogActionAddRequirement => 'Add requirement';

  @override
  String get mermaidCatalogActionAddElement => 'Add element';

  @override
  String get mermaidCatalogActionAddVerification => 'Add verification';

  @override
  String get mermaidCatalogGanttDependencyBaseTask => 'Dependency base task';

  @override
  String get mermaidCatalogGanttDependentTaskName => 'Follow-up task';

  @override
  String get startupMigrationTitle => 'Data format upgrade complete';

  @override
  String get startupMigrationBody =>
      'Your data has been migrated to the new format. Restart the app to use the updated version.';

  @override
  String get startupMigrationExit => 'Exit app';

  @override
  String get startupMigrationRestart => 'Restart now';

  @override
  String get startupRecoveryTitle => 'App startup error';

  @override
  String get startupRecoveryFallbackMessage =>
      'A data format issue was encountered during startup and repaired automatically. Please try again.';

  @override
  String get startupRecoveryRetry => 'Retry';

  @override
  String asrFailureDiagnosticFormat(
    Object category,
    Object stage,
    Object chunk,
    Object message,
  ) {
    return 'ASR $category at $stage$chunk: $message';
  }

  @override
  String asrFailureChunkPosition(Object index, Object count) {
    return ', chunk $index/$count';
  }

  @override
  String asrFailureRequestFailed(Object detail) {
    return 'Request failed: $detail';
  }

  @override
  String asrChunkAllFailed(Object count) {
    return 'Chunked transcription failed ($count chunks, none succeeded)';
  }

  @override
  String asrChunkIncomplete(Object succeeded, Object count) {
    return 'Chunked transcription is incomplete ($succeeded/$count chunks succeeded)';
  }

  @override
  String asrChunkSucceeded(Object detail) {
    return 'Succeeded: $detail';
  }

  @override
  String asrChunkFailed(Object detail) {
    return 'Failed: $detail';
  }

  @override
  String asrChunkUncertain(Object detail) {
    return 'Outcome uncertain: $detail';
  }

  @override
  String asrChunkDetails(
    Object index,
    Object start,
    Object end,
    Object status,
  ) {
    return 'Chunk $index ($start–${end}s) $status';
  }

  @override
  String asrChunkCheckpointFailure(Object detail) {
    return 'Saving chunk status failed: $detail';
  }

  @override
  String get asrChunkUncertainGuidance =>
      'Request outcome is uncertain. Retrying has stopped to avoid duplicate submissions. Select the audio again to create a new task.';

  @override
  String asrRetryAudioLost(Object audioName) {
    return 'The original audio file was lost. Select the audio again to retry: $audioName';
  }

  @override
  String asrRetryAudioCorrupt(Object audioName) {
    return 'The original audio file is corrupted. Select the audio again to retry: $audioName';
  }

  @override
  String asrFailureChunkIndex(Object index) {
    return ', chunk $index';
  }

  @override
  String get asrChunkDetailsSeparator => '; ';

  @override
  String asrRecognitionFailed(Object detail) {
    return 'ASR recognition failed: $detail';
  }

  @override
  String get asrFailureCategoryAuthentication => 'authentication';

  @override
  String get asrFailureCategoryRateLimit => 'rate limit';

  @override
  String get asrFailureCategorySizeLimit => 'size limit';

  @override
  String get asrFailureCategoryNetwork => 'network';

  @override
  String get asrFailureCategoryResponseParsing => 'response parsing';

  @override
  String get asrFailureCategoryLocalProcessing => 'local processing';

  @override
  String get asrFailureCategoryProvider => 'provider';

  @override
  String get asrFailureCategoryUnknown => 'unknown';

  @override
  String get asrFailureStagePreprocessing => 'preprocessing';

  @override
  String get asrFailureStageEncoding => 'encoding';

  @override
  String get asrFailureStageValidation => 'validation';

  @override
  String get asrFailureStageRequest => 'request';

  @override
  String get asrFailureStageUploading => 'uploading';

  @override
  String get asrFailureStageWaiting => 'waiting';

  @override
  String get asrFailureStageReceiving => 'receiving';

  @override
  String get asrFailureStageResponse => 'response';

  @override
  String get asrFailureStageParsing => 'parsing';

  @override
  String get asrFailureStageStorage => 'storage';

  @override
  String get chatMissingProvider => 'Please configure a chat provider first';

  @override
  String anthropicStreamApiError(Object detail) {
    return 'Anthropic API error: $detail';
  }

  @override
  String get anthropicStreamUnknownError => 'Unknown error';

  @override
  String chatHttpRequestFailed(Object statusCode, Object detail) {
    return 'API request failed (HTTP $statusCode): $detail';
  }

  @override
  String get fileUploadApiKeyMissing =>
      'API key is not configured; file upload is unavailable';

  @override
  String get fileUploadApiUrlMissing =>
      'API URL is not configured; file upload is unavailable';

  @override
  String get fileUploadContentEmpty => 'File content is empty';

  @override
  String get fileUploadFilenameEmpty => 'File name is empty';

  @override
  String get fileUploadMimeTypeEmpty => 'MIME type is empty';

  @override
  String get fileUploadPurposeEmpty => 'Upload purpose is empty';

  @override
  String get fileUploadCanceled => 'File upload was canceled';

  @override
  String get fileUploadCreateMissingId =>
      'Upload creation failed: response is missing upload id';

  @override
  String get fileUploadPartMissingId =>
      'Part upload failed: response is missing part id';

  @override
  String get fileUploadCompleteMissingFile =>
      'Upload completion failed: response is missing file object';

  @override
  String get fileUploadMissingFileId =>
      'File upload failed: response is missing file id';

  @override
  String fileUploadRequestFailedStatus(Object statusCode, Object detail) {
    return 'File upload request failed (HTTP $statusCode): $detail';
  }

  @override
  String fileUploadRequestFailed(Object detail) {
    return 'File upload request failed: $detail';
  }

  @override
  String get chatApiKeyNotConfigured => 'API key is not configured';

  @override
  String chatStreamError(Object detail) {
    return 'API stream error: $detail';
  }

  @override
  String get chatChoicesMissing => 'API response has no choices';

  @override
  String get chatContentBlocksMissing => 'API response has no content blocks';

  @override
  String get chatResponseContentEmpty => 'API response content is empty';

  @override
  String chatRequestFailed(Object detail) {
    return 'Request failed: $detail';
  }

  @override
  String get startupTagline => 'Your learning assistant';

  @override
  String get startupProgressDataSafety => 'Checking data safety...';

  @override
  String get startupProgressFormatVersion => 'Checking data format version...';

  @override
  String get startupProgressDataFormat => 'Validating data formats...';

  @override
  String get startupProgressDataIntegrity => 'Checking data integrity...';

  @override
  String get startupProgressResults => 'Processing check results...';

  @override
  String startupProgressCompleteWithWarnings(Object warning) {
    return 'Startup complete (note: $warning)';
  }

  @override
  String get startupProgressCompleteAfterMigration =>
      'Data checks complete. Preparing to start the app.';

  @override
  String get startupProgressReady => 'Preparing to start the app.';

  @override
  String startupWarningErrorCount(Object count) {
    return 'Found $count data issue(s):';
  }

  @override
  String startupWarningWarningCount(Object count) {
    return '$count warning(s):';
  }

  @override
  String get startupIssueProviderEntriesInvalid =>
      'Provider entries have an invalid format: expected a JSON array.';

  @override
  String startupIssueProviderEntryInvalid(Object index) {
    return 'Provider entry $index is null or has an invalid type.';
  }

  @override
  String startupIssueProviderIdMissing(Object index) {
    return 'Provider entry $index is missing an ID or has an empty ID.';
  }

  @override
  String startupIssueProviderTypeMissing(Object index) {
    return 'Provider entry $index is missing a type or has an empty type.';
  }

  @override
  String startupIssueProviderNameMissing(Object index) {
    return 'Provider entry $index is missing a name or has an empty name.';
  }

  @override
  String startupIssueProviderListInvalid(Object index, Object field) {
    return 'Provider entry $index field $field is not a valid list.';
  }

  @override
  String startupIssueProviderNestedItemInvalid(Object index, Object field) {
    return 'Provider entry $index, $field contains an invalid item that may cause a parsing failure.';
  }

  @override
  String get startupIssueConversationsInvalid =>
      'Conversations have an invalid format: expected a JSON array.';

  @override
  String startupIssueConversationInvalid(Object index) {
    return 'Conversation $index is null or has an invalid type.';
  }

  @override
  String startupIssueConversationIdMissing(Object index) {
    return 'Conversation $index is missing an ID.';
  }

  @override
  String startupIssueConversationMessagesMissing(Object index) {
    return 'Conversation $index is missing its messages field.';
  }

  @override
  String startupIssueConversationMessagesInvalid(Object index) {
    return 'Conversation $index messages field is not a valid list.';
  }

  @override
  String startupIssueUnknownProviderType(Object index, Object type) {
    return 'Provider entry $index uses unknown provider type \"$type\" and may not work correctly.';
  }

  @override
  String get startupErrorTitle => 'App startup failed';

  @override
  String startupErrorDetails(Object error) {
    return 'Error: $error';
  }

  @override
  String get renderErrorTitle => 'Interface rendering error';

  @override
  String get renderErrorDebugTitle => 'Interface rendering error (Debug mode)';

  @override
  String get renderErrorRestartMessage => 'Please try restarting the app.';

  @override
  String get batchDlgFileName => 'File name';

  @override
  String get batchDlgFolderName => 'Folder name';

  @override
  String get batchDlgFileNameConflict =>
      'Another file in this folder has the same name';

  @override
  String get batchDlgFolderNameConflict =>
      'A folder with the same name already exists at the target location';

  @override
  String get batchDlgFolderNameSwapConflict =>
      'Folder names cannot be exchanged in the same batch';

  @override
  String get batchDlgControlCharacterError =>
      'Name cannot contain control characters';

  @override
  String get batchDlgNameWhitespaceError =>
      'Name cannot begin or end with whitespace; use the whitespace cleanup rule';

  @override
  String batchDlgNameEmpty(String kind) {
    return '$kind cannot be empty';
  }

  @override
  String batchDlgNameTrailingWhitespace(String kind) {
    return '$kind cannot end with whitespace';
  }

  @override
  String batchDlgNameTooLong(String kind, String count) {
    return '$kind cannot exceed $count characters';
  }

  @override
  String batchDlgNameIllegalCharacters(String kind) {
    return '$kind cannot contain Windows-invalid characters';
  }

  @override
  String batchDlgNameTrailingDot(String kind) {
    return '$kind cannot end with a period';
  }

  @override
  String batchDlgNameReserved(String kind) {
    return '$kind cannot use a reserved Windows name';
  }

  @override
  String get batchDlgIntermediateNameTooLong =>
      'An intermediate name is too long; adjust the rules';

  @override
  String batchDlgTemplateMissingDate(String date) {
    return 'This item has no $date date; adjust the template';
  }

  @override
  String get batchDlgCreatedDate => 'creation';

  @override
  String get batchDlgModifiedDate => 'modification';

  @override
  String get connectivityTestHttpSuccess => 'HTTP tool request succeeded';

  @override
  String get connectivityTestHttpFailure => 'HTTP tool request failed';

  @override
  String get connectivityTestInvalidMcpConfig => 'Invalid MCP configuration';

  @override
  String get connectivityTestMissingTransport =>
      'A valid transport type configuration is missing.';

  @override
  String get connectivityTestStdioUnsupported =>
      'stdio is not supported on this platform';

  @override
  String get connectivityTestStdioDesktopOnly =>
      'stdio MCP requires starting a local process. Test it in the Stroom desktop app.';

  @override
  String get connectivityTestInvalidContent => 'Invalid test content';

  @override
  String get connectivityTestMethodMustBeString => 'method must be a string.';

  @override
  String get connectivityTestUnsupportedMethod => 'Unsupported test method';

  @override
  String get connectivityTestReadOnlyMethodOnly =>
      'To avoid writing remote business data, MCP connectivity tests only allow the read-only tools/list method.';

  @override
  String get connectivityTestParamsMustBeObject =>
      'params must be a JSON object.';

  @override
  String get connectivityTestMcpConnectionFailed =>
      'Could not connect to the MCP service';

  @override
  String get connectivityTestCheckConnectionSettings =>
      'Check the address, authentication, and network, or view the app log for connection details.';

  @override
  String get connectivityTestRemainingToolsOmitted =>
      '; remaining tools omitted';

  @override
  String get connectivityTestMcpSuccess => 'MCP connectivity test succeeded';

  @override
  String connectivityTestToolNames(Object names) {
    return ': $names';
  }

  @override
  String connectivityTestMcpSuccessDetails(
    int count,
    String names,
    String suffix,
  ) {
    return 'Connection and tools/list request succeeded; found $count tools$names$suffix.';
  }

  @override
  String get connectivityTestTodoMutationBlocked =>
      'Test parameters would modify todo data';

  @override
  String get connectivityTestTodoReadOnly =>
      'To protect the current session todo list, omit todos or set it to null in connectivity tests.';

  @override
  String get connectivityTestUnknownBuiltin => 'Unknown built-in tool';

  @override
  String connectivityTestBuiltinExecutorMissing(String toolName) {
    return 'No test executor found for tool \"$toolName\".';
  }

  @override
  String get connectivityTestBuiltinSuccess => 'Built-in tool test succeeded';

  @override
  String get connectivityTestBuiltinFailure => 'Built-in tool test failed';

  @override
  String get connectivityTestTopLevelObjectRequired =>
      'Test content must be a top-level JSON object.';

  @override
  String get connectivityTestRequestTimeout =>
      'Request timed out. Check the service response and network.';

  @override
  String connectivityTestMcpRequestTimeout(String method) {
    return 'MCP request timed out: $method';
  }

  @override
  String get connectivityTestResultTruncated => '… (result truncated)';

  @override
  String get toolResultWebSearchEmptyQuery =>
      'Error: The search query cannot be empty.';

  @override
  String toolResultWebSearchInvalidSource(Object source) {
    return 'Error: Unsupported search engine \"$source\". Supported values: google, bing, baidu.';
  }

  @override
  String toolResultWebSearchFallback(
    Object preferred,
    Object reason,
    Object fallback,
  ) {
    return 'The preferred engine $preferred $reason; switched to $fallback.';
  }

  @override
  String get toolResultWebSearchNotFound =>
      'No relevant search results were found.';

  @override
  String toolResultWebSearchNotFoundFrom(Object sources) {
    return 'No relevant search results were found ($sources explicitly returned no results).';
  }

  @override
  String toolResultWebSearchIncomplete(Object sources, Object failures) {
    return 'Search incomplete: $sources explicitly returned no results; other engines were unavailable or returned pages that could not be parsed: $failures';
  }

  @override
  String toolResultWebSearchUnavailable(Object failures) {
    return 'Error: All search engines are unavailable. $failures';
  }

  @override
  String toolResultWebSearchResultsHeader(Object source) {
    return 'Search results from $source:';
  }

  @override
  String get toolResultWebSearchLinkLabel => 'Link';

  @override
  String get toolResultWebSearchSummaryLabel => 'Summary';

  @override
  String get toolResultWebSearchEmptyResults =>
      'No relevant search results were found.';

  @override
  String get toolResultTodoInvalid =>
      'Error: The todos parameter must be an array (omit it or pass null to read the todo list).';

  @override
  String get toolResultTodoEmpty => 'There are no todo items yet.';

  @override
  String toolResultTodoCount(Object count) {
    return 'Active todo items: $count';
  }

  @override
  String toolResultMcpReconnectFailed(Object server) {
    return 'Error: Could not reconnect to MCP server \"$server\".';
  }

  @override
  String toolResultMcpUnavailable(Object server) {
    return 'Error: MCP server \"$server\" is currently unavailable.';
  }

  @override
  String toolResultMcpNoTools(Object server) {
    return 'Error: MCP server \"$server\" failed to connect or returned no tools. Check the server configuration.';
  }

  @override
  String toolResultMcpAliasedName(Object tool, Object alias) {
    return 'Real tool \"$tool\" is published under the call name \"$alias\" on this server.';
  }

  @override
  String toolResultMcpDuplicateNames(Object tool, Object routes) {
    return 'Tool \"$tool\" is provided by multiple MCP servers; use the matching call name: $routes.';
  }

  @override
  String toolResultMcpAliasedConflict(Object tool) {
    return 'Error: Real tool \"$tool\" has a name conflict. Use one of the call names listed above.';
  }

  @override
  String toolResultMcpMissingTool(Object server, Object tool) {
    return 'Error: MCP server \"$server\" has no tool named \"$tool\".';
  }

  @override
  String toolResultMcpAvailableTools(Object tools) {
    return 'Tools available on this server: $tools. Use these names instead.';
  }

  @override
  String toolResultMcpAliasConflict(Object tool, Object routes) {
    return 'Error: MCP tool \"$tool\" currently has a conflicting alias. Use the matching call name: $routes.';
  }

  @override
  String toolResultToolDisabled(Object tool) {
    return 'Error: Tool \"$tool\" is disabled.';
  }

  @override
  String toolResultToolUnknown(Object tool) {
    return 'Error: Unknown tool \"$tool\"';
  }

  @override
  String get toolResultWebSearchFallbackNoResults => 'returned no results';

  @override
  String get toolResultWebSearchFallbackUnavailable =>
      'is temporarily unavailable';

  @override
  String toolResultMcpServerRoute(Object server) {
    return '(MCP server $server)';
  }

  @override
  String get toolResultWebSearchUnparsedResults =>
      'returned a page that could not be parsed';

  @override
  String get toolResultSearchTitleLabel => 'Title';

  @override
  String get toolResultSearchContentLabel => 'Content';

  @override
  String toolResultHttpApiKeyMissing(Object provider) {
    return 'Error: $provider API key is not configured. Configure it in settings.';
  }

  @override
  String toolResultHttpUrlMissing(Object provider) {
    return 'Error: $provider instance URL is not configured. Configure it in settings.';
  }

  @override
  String toolResultHttpRequestFailedStatus(Object provider, Object statusCode) {
    return 'Error: $provider request failed (HTTP $statusCode)';
  }

  @override
  String toolResultHttpRequestFailed(Object provider, Object detail) {
    return 'Error: $provider request failed: $detail';
  }

  @override
  String toolResultHttpUnknownTool(Object provider) {
    return 'Error: Unknown HTTP tool \"$provider\"';
  }

  @override
  String toolResultMcpNotConnected(Object server) {
    return 'Error: MCP server \"$server\" is not connected.';
  }

  @override
  String toolResultMcpNoResponse(Object tool) {
    return 'Error: No response from MCP tool \"$tool\".';
  }

  @override
  String toolResultMcpCallFailed(Object detail) {
    return 'Error: $detail';
  }

  @override
  String get httpToolBraveDescription =>
      'Search the web with the Brave Search API. Requires an API key.';

  @override
  String get httpToolBochaDescription =>
      'Search the web with the Bocha AI Search API. Requires an API key.';

  @override
  String get httpToolQueritDescription =>
      'Search the web with Querit Search. Requires an API key.';

  @override
  String get httpToolSearxngDescription =>
      'A privacy-focused, self-hosted metasearch engine that aggregates search sources. Requires an instance URL.';

  @override
  String get httpToolSearchQueryDescription => 'Search terms.';

  @override
  String get httpToolSearchCountDescription => 'Number of results to return.';

  @override
  String get httpToolSearchCountMax20Description =>
      'Number of results to return (maximum 20).';

  @override
  String backupRestoreApkgImportSummary(int decks, int notes, int cards) {
    return 'Imported $decks decks, $notes notes, and $cards cards';
  }

  @override
  String backupRestoreApkgFileNotFound(String path) {
    return 'The selected .apkg file could not be found: $path';
  }

  @override
  String get backupRestoreApkgInvalidArchive =>
      'The selected .apkg file is damaged or is not a valid archive.';

  @override
  String get backupRestoreApkgCollectionMissing =>
      'The .apkg file does not contain collection.anki2.';

  @override
  String backupRestoreApkgTargetMissing(String path) {
    return 'Open Anki flashcards before importing or exporting a deck: $path';
  }

  @override
  String get backupRestoreApkgDatabaseCorrupt =>
      'The Anki collection database is damaged.';

  @override
  String backupRestoreApkgLocalFileFailure(String path) {
    return 'Could not access the local Anki file: $path';
  }

  @override
  String backupRestoreApkgUnexpectedError(String path) {
    return 'The .apkg operation failed while accessing this path: $path';
  }

  @override
  String get backupRestoreApkgOperationFailed =>
      'The .apkg operation failed because the file or database could not be read.';

  @override
  String backupRestoreApkgExportFailed(String path) {
    return 'The Anki deck could not be packaged from this database: $path';
  }

  @override
  String get ankiSyncStatusProtocolFailed =>
      'The sync server response is invalid or incomplete. Check that the server supports Anki sync v10.';

  @override
  String get ankiSyncStatusLoginRequired =>
      'Log in to Anki sync before continuing.';

  @override
  String get ankiSyncStatusInvalidServerUrl =>
      'Enter a valid HTTP or HTTPS sync server address.';

  @override
  String get ankiSyncStatusHttpsRequired =>
      'Remote self-hosted sync servers must use HTTPS.';

  @override
  String get ankiSyncStatusConnectionTimeout =>
      'The sync request timed out. Check the server address and network, then retry.';

  @override
  String get ankiSyncStatusTlsFailure =>
      'The server certificate could not be verified. Check the certificate or configure a custom CA.';

  @override
  String get ankiSyncStatusConnectionFailure =>
      'Could not connect to the sync server. Check the address and network.';

  @override
  String get ankiSyncStatusRequestFailure =>
      'The sync request failed. Check the server and network, then retry.';

  @override
  String ankiSyncStatusServerHttpError(int statusCode) {
    return 'The sync server returned HTTP $statusCode.';
  }

  @override
  String ankiSyncStatusResponseTooLarge(int limitMb) {
    return 'The sync response exceeded the $limitMb MB limit.';
  }

  @override
  String get ankiSyncStatusLocalFileFailure =>
      'A local sync file could not be read or cleaned up. Check disk access and retry.';

  @override
  String get ankiSyncStatusCollectionInvalid =>
      'The collection could not be opened, updated, or passed SQLite/schema validation. Restore a valid collection or download it again.';

  @override
  String ankiSyncStatusServerAuthRejected(int statusCode) {
    return 'The sync server rejected the request (HTTP $statusCode). Check the login credentials and server permissions.';
  }

  @override
  String ankiSyncStatusServerEndpointNotFound(int statusCode) {
    return 'The sync endpoint could not be found (HTTP $statusCode). Check the server address.';
  }

  @override
  String get ankiSyncStatusMediaProtocolFailed =>
      'The media sync server returned an invalid response. Check that it supports Anki media sync and try again.';

  @override
  String get ankiSyncStatusMediaIndexCorrupt =>
      'The local media sync index is corrupted. Reset media sync data and try again.';

  @override
  String get ankiSyncStatusMediaIndexFailure =>
      'The local media sync index could not be read or updated.';

  @override
  String get ankiSyncStatusMediaChecksumMismatch =>
      'A downloaded media file failed checksum validation. Retry media sync.';

  @override
  String ankiSyncStatusMediaFilenameConflict(String filename) {
    return 'The media file “$filename” has conflicting local and server changes. Back it up and resolve the name conflict before retrying.';
  }

  @override
  String ankiSyncStatusMediaInvalidFilename(String filename) {
    return 'The media filename “$filename” cannot be synchronized. Rename it to a valid Anki filename and retry.';
  }

  @override
  String ankiSyncStatusMediaFileSizeLimit(int limitMb) {
    return 'A media file is empty or exceeds the $limitMb MB limit.';
  }

  @override
  String ankiSyncStatusMediaBatchLimitExceeded(int count, int limit) {
    return 'The media archive contains $count entries; the maximum is $limit including its manifest.';
  }

  @override
  String get ankiSyncStatusMediaSanityCheckFailed =>
      'Media sync verification failed. Retry the sync.';

  @override
  String get ankiWebSyncUnsupportedPlatform =>
      'Sign in to AnkiWeb to sync on web. Open Anki settings with the cloud icon to log in.';

  @override
  String get ankiWebDecksUnsupportedPlatform =>
      'To browse or manage decks on web, sign in to AnkiWeb using the cloud icon.';

  @override
  String get ankiStatsUnsupportedPlatform =>
      'Anki statistics are unavailable on this platform.';

  @override
  String get ankiSyncStatusDeviceClockMismatch =>
      'The device clock differs from the sync server by more than 5 minutes. Correct the clock and try again.';

  @override
  String get ankiSyncStatusFullDownloadRequired =>
      'The sync sanity check failed and local changes were rolled back. Download the server collection in full, then try again.';

  @override
  String get ankiSyncStatusFullTransferRequired =>
      'This collection cannot be synchronized incrementally. Choose a full upload or download to continue.';

  @override
  String get ankiSyncStatusIncrementalSyncFailed =>
      'Incremental sync could not complete. Check the server and connection, then try again.';

  @override
  String get emojiCategorySmileys => 'Smileys';

  @override
  String get emojiCategoryPeople => 'People';

  @override
  String get emojiCategoryAnimals => 'Animals';

  @override
  String get emojiCategoryFood => 'Food';

  @override
  String get emojiCategoryActivities => 'Activities';

  @override
  String get emojiCategoryTravel => 'Travel';

  @override
  String get emojiCategoryObjects => 'Objects';

  @override
  String get emojiCategorySymbols => 'Symbols';

  @override
  String get emojiCategoryFlags => 'Flags';

  @override
  String get languageNameSpanish => 'Spanish';

  @override
  String get languageNameJapanese => 'Japanese';

  @override
  String get languageNameFrench => 'French';

  @override
  String get languageNameGerman => 'German';

  @override
  String get languageNameArabic => 'Arabic';

  @override
  String fileManagerDeleteEmptyFolderWithSubfoldersConfirm(
    num count,
    Object name,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Its $count nested folders will also be deleted.',
      one: 'Its 1 nested folder will also be deleted.',
    );
    return 'Delete empty folder “$name”? $_temp0';
  }

  @override
  String get providerMaxUploadSizePositive =>
      'Maximum upload size must be a positive number.';

  @override
  String get ocrSamplingTemperatureOutOfRange =>
      'Stored temperature is outside 0–2. Adjust the slider or turn it off before saving.';

  @override
  String get ocrSamplingTopPOutOfRange =>
      'Stored top-P is outside 0–1. Adjust the slider or turn it off before saving.';

  @override
  String get ocrSamplingSliderRepairRequired =>
      'Adjust each out-of-range sampling slider or turn it off before saving.';

  @override
  String get endpointResponsesApi => 'OpenAI Responses API';

  @override
  String get providerResponsesEndpointHelp =>
      'Use the Responses URL configured for this provider, such as /v1/responses. Stroom sends it as configured.';

  @override
  String get assistantSchemaNonEmptyString => 'Non-empty string';

  @override
  String get assistantSchemaIso8601OptionalString =>
      'ISO 8601 string, optional';

  @override
  String get assistantSchemaOptionalObject => 'Optional object';

  @override
  String get assistantSchemaObjectList => 'Object list';

  @override
  String get assistantSchemaSameOriginRelativePath =>
      'Same-origin relative path';

  @override
  String get assistantSchemaSha256HexString =>
      '64-character hexadecimal string';

  @override
  String get assistantSchemaOptionalStringList => 'Optional string list';

  @override
  String get assistantSchemaPositiveInteger => 'Positive integer';

  @override
  String get assistantSchemaInteger => 'Integer';

  @override
  String get assistantSchemaModelConfiguredOnDevice =>
      'Model configured on this device';

  @override
  String get assistantSchemaOptionalStringListNoTools =>
      'Optional string list (no tools currently available)';

  @override
  String get assistantSchemaOptionalString => 'Optional string';

  @override
  String get assistantSchemaString => 'String';

  @override
  String get assistantSchemaCharacterRangeBool =>
      '100–100000 characters / bool';

  @override
  String get attachmentHealth => 'Attachment health';

  @override
  String get attachmentMissing => 'Original missing';

  @override
  String get attachmentPreviewOnly => 'Preview only';

  @override
  String get attachmentRelink => 'Relink file';

  @override
  String get attachmentCheckFailed =>
      'Could not check or save attachments. Please retry.';

  @override
  String get attachmentMismatch =>
      'The file size or content does not match the original.';

  @override
  String get attachmentFixed => 'Attachment restored';

  @override
  String get attachmentScan => 'Check files';

  @override
  String get attachmentDraft => 'Draft';

  @override
  String get attachmentTotal => 'Attachments';

  @override
  String get attachmentRepair => 'Find local copy';

  @override
  String attachmentExportIssues(int count) {
    return 'Attachment issues ($count)';
  }

  @override
  String get attachmentExportExplanation =>
      'Some original files are missing or have invalid references. Continuing keeps the messages and attachment details. Stroom will try to repair the affected attachments at the next startup.';

  @override
  String get attachmentExportContinue => 'Continue backup';

  @override
  String get mermaidWorkspaceXychart => 'Bar and line chart';

  @override
  String get mermaidWorkspaceArchitecture => 'Architecture';

  @override
  String get mermaidWorkspaceC4 => 'C4 architecture';

  @override
  String get mermaidWorkspaceKanban => 'Kanban';

  @override
  String get mermaidWorkspaceRadar => 'Radar chart';

  @override
  String get mermaidWorkspaceSankey => 'Sankey diagram';

  @override
  String get mermaidWorkspaceQuadrant => 'Quadrant chart';

  @override
  String get mermaidWorkspaceTreemap => 'Treemap';

  @override
  String get mermaidWorkspaceVenn => 'Venn diagram';

  @override
  String get mermaidWorkspacePacket => 'Packet diagram';

  @override
  String get mermaidWorkspaceIshikawa => 'Fishbone diagram';

  @override
  String get mermaidWorkspaceCynefin => 'Cynefin framework';

  @override
  String get mermaidWorkspaceEventModeling => 'Event modeling';

  @override
  String get mermaidWorkspaceRailroad => 'Railroad diagram';

  @override
  String get mermaidWorkspaceWardley => 'Wardley map';

  @override
  String get mermaidWorkspaceNewchart => 'New chart';

  @override
  String get mermaidWorkspacePastecode => 'Paste code';

  @override
  String get mermaidWorkspaceSearchcharts => 'Search charts';

  @override
  String get mermaidWorkspaceAll => 'All';

  @override
  String get mermaidWorkspaceLogic => 'Logic';

  @override
  String get mermaidWorkspaceData => 'Data';

  @override
  String get mermaidWorkspaceSoftware => 'Software';

  @override
  String get mermaidWorkspacePlanning => 'Planning';

  @override
  String get mermaidWorkspaceAnalysis => 'Analysis';

  @override
  String get mermaidWorkspaceRecent => 'Recent';

  @override
  String get mermaidWorkspaceAllcharts => 'All charts';

  @override
  String get mermaidWorkspaceNomatches => 'No matches';

  @override
  String get mermaidWorkspaceView => 'View';

  @override
  String get mermaidWorkspaceVisualeditor => 'Visual editor';

  @override
  String get mermaidWorkspaceAutomatic => 'Automatic';

  @override
  String get mermaidWorkspaceStacked => 'Stacked';

  @override
  String get mermaidWorkspaceSidebyside => 'Side by side';

  @override
  String get mermaidWorkspaceResizepanels => 'Resize panels';

  @override
  String get mermaidWorkspaceCodeonly => 'Code only';

  @override
  String get mermaidWorkspaceLastvalidpreview => 'Last valid preview';

  @override
  String get mermaidWorkspaceReferencedvalue =>
      'Read only because this value is referenced';

  @override
  String get mermaidWorkspaceRenametaskID =>
      'Rename this task ID in code first';

  @override
  String get mermaidWorkspaceProtecteditem =>
      'Deletion is unavailable to preserve the diagram structure';

  @override
  String get mermaidWorkspaceChecksource => 'Check source';

  @override
  String get mermaidWorkspaceCheckfields => 'Check fields';

  @override
  String get mermaidWorkspaceAddstep => 'Add step';

  @override
  String get mermaidWorkspaceAdddecision => 'Add decision';

  @override
  String get mermaidWorkspaceConnect => 'Connect';

  @override
  String get mermaidWorkspaceStyle => 'Style';

  @override
  String get mermaidWorkspaceNode => 'Node';

  @override
  String get mermaidWorkspaceEditnode => 'Edit node';

  @override
  String get mermaidWorkspaceNodename => 'Node name';

  @override
  String get mermaidWorkspaceNodetype => 'Node type';

  @override
  String get mermaidWorkspaceStep => 'Step';

  @override
  String get mermaidWorkspaceDecision => 'Decision';

  @override
  String get mermaidWorkspaceStart => 'Start';

  @override
  String get mermaidWorkspaceEnd => 'End';

  @override
  String get mermaidWorkspaceFrom => 'From';

  @override
  String get mermaidWorkspaceTo => 'To';

  @override
  String get mermaidWorkspaceEdge => 'Edge';

  @override
  String get mermaidWorkspaceLabel => 'Label';

  @override
  String get mermaidWorkspaceDirection => 'Direction';

  @override
  String get mermaidWorkspaceToptobottom => 'Top to bottom';

  @override
  String get mermaidWorkspaceBottomtotop => 'Bottom to top';

  @override
  String get mermaidWorkspaceLefttoright => 'Left to right';

  @override
  String get mermaidWorkspaceRighttoleft => 'Right to left';

  @override
  String get mermaidWorkspaceUndo => 'Undo';

  @override
  String get mermaidWorkspaceRedo => 'Redo';

  @override
  String get mermaidWorkspaceEdititems => 'Edit items';

  @override
  String get mermaidWorkspaceSort => 'Sort';

  @override
  String get mermaidWorkspaceHidevalues => 'Hide values';

  @override
  String get mermaidWorkspaceShowvalues => 'Show values';

  @override
  String get mermaidWorkspaceAdddata => 'Add data';

  @override
  String get mermaidWorkspaceTitle => 'Title';

  @override
  String get mermaidWorkspaceName => 'Name';

  @override
  String get mermaidWorkspaceSection => 'Section';

  @override
  String get mermaidWorkspaceMessage => 'Message';

  @override
  String get mermaidWorkspaceReply => 'Reply';

  @override
  String get mermaidWorkspaceParticipant => 'Participant';

  @override
  String get mermaidWorkspaceClass => 'Class';

  @override
  String get mermaidWorkspaceInheritance => 'Inheritance';

  @override
  String get mermaidWorkspaceChild => 'Child';

  @override
  String get mermaidWorkspaceParent => 'Parent';

  @override
  String get mermaidWorkspaceState => 'State';

  @override
  String get mermaidWorkspaceOnetomany => 'One to many';

  @override
  String get mermaidWorkspaceRelation => 'Relation';

  @override
  String get mermaidWorkspaceEntity => 'Entity';

  @override
  String get mermaidWorkspaceTask => 'Task';

  @override
  String get mermaidWorkspaceID => 'ID';

  @override
  String get mermaidWorkspaceDays => 'Days';

  @override
  String get mermaidWorkspaceMilestone => 'Milestone';

  @override
  String get mermaidWorkspaceDate => 'Date';

  @override
  String get mermaidWorkspaceValue => 'Value';

  @override
  String get mermaidWorkspaceScore => 'Score';

  @override
  String get mermaidWorkspaceActor => 'Actor';

  @override
  String get mermaidWorkspaceCommit => 'Commit';

  @override
  String get mermaidWorkspaceBranch => 'Branch';

  @override
  String get mermaidWorkspacePeriod => 'Period';

  @override
  String get mermaidWorkspaceEvent => 'Event';

  @override
  String get mermaidWorkspaceBlock => 'Block';

  @override
  String get mermaidWorkspaceRequirement => 'Requirement';

  @override
  String get mermaidWorkspaceDescription => 'Description';

  @override
  String get mermaidWorkspaceDataseries => 'Data series';

  @override
  String get mermaidWorkspaceKind => 'Kind';

  @override
  String get mermaidWorkspaceSeriesname => 'Series name';

  @override
  String get mermaidWorkspaceValues => 'Values';

  @override
  String get mermaidWorkspaceService => 'Service';

  @override
  String get mermaidWorkspaceServiceID => 'Service ID';

  @override
  String get mermaidWorkspaceIcon => 'Icon';

  @override
  String get mermaidWorkspaceGroup => 'Group';

  @override
  String get mermaidWorkspaceConnection => 'Connection';

  @override
  String get mermaidWorkspaceFromservice => 'From service';

  @override
  String get mermaidWorkspaceFromside => 'From side';

  @override
  String get mermaidWorkspaceToside => 'To side';

  @override
  String get mermaidWorkspaceToservice => 'To service';

  @override
  String get mermaidWorkspacePerson => 'Person';

  @override
  String get mermaidWorkspaceRelationship => 'Relationship';

  @override
  String get mermaidWorkspaceFromID => 'From ID';

  @override
  String get mermaidWorkspaceToID => 'To ID';

  @override
  String get mermaidWorkspaceTaskcard => 'Task card';

  @override
  String get mermaidWorkspaceTaskID => 'Task ID';

  @override
  String get mermaidWorkspaceCapabilitycurve => 'Capability curve';

  @override
  String get mermaidWorkspaceCurvename => 'Curve name';

  @override
  String get mermaidWorkspaceAxis => 'Axis';

  @override
  String get mermaidWorkspaceFlow => 'Flow';

  @override
  String get mermaidWorkspaceSource => 'Source';

  @override
  String get mermaidWorkspaceTarget => 'Target';

  @override
  String get mermaidWorkspaceAmount => 'Amount';

  @override
  String get mermaidWorkspacePoint => 'Point';

  @override
  String get mermaidWorkspaceXposition => 'X position';

  @override
  String get mermaidWorkspaceYposition => 'Y position';

  @override
  String get mermaidWorkspaceTreemapitem => 'Treemap item';

  @override
  String get mermaidWorkspaceItem => 'Item';

  @override
  String get mermaidWorkspaceSet => 'Set';

  @override
  String get mermaidWorkspaceSetID => 'Set ID';

  @override
  String get mermaidWorkspaceSize => 'Size';

  @override
  String get mermaidWorkspacePacketfield => 'Packet field';

  @override
  String get mermaidWorkspaceStartbit => 'Start bit';

  @override
  String get mermaidWorkspaceEndbit => 'End bit';

  @override
  String get mermaidWorkspaceCause => 'Cause';

  @override
  String get mermaidWorkspaceDomainitem => 'Domain item';

  @override
  String get mermaidWorkspaceEventframe => 'Event frame';

  @override
  String get mermaidWorkspaceFrame => 'Frame';

  @override
  String get mermaidWorkspaceType => 'Type';

  @override
  String get mermaidWorkspaceGrammarrule => 'Grammar rule';

  @override
  String get mermaidWorkspaceRulename => 'Rule name';

  @override
  String get mermaidWorkspaceExpression => 'Expression';

  @override
  String get mermaidWorkspaceComponent => 'Component';

  @override
  String get mermaidWorkspaceEvolution => 'Evolution';

  @override
  String get mermaidWorkspaceVisibility => 'Visibility';

  @override
  String get mermaidWorkspaceEdit => 'Edit';

  @override
  String get mermaidWorkspaceLegend => 'Legend';

  @override
  String get mermaidWorkspaceColor => 'Color';

  @override
  String get mermaidWorkspaceBlue => 'Blue';

  @override
  String get mermaidWorkspaceGreen => 'Green';

  @override
  String get mermaidWorkspaceOrange => 'Orange';

  @override
  String get mermaidWorkspacePurple => 'Purple';

  @override
  String get mermaidWorkspaceFit => 'Fit';

  @override
  String get mermaidWorkspaceAddbranch => 'Add branch';

  @override
  String get mermaidWorkspaceOptional => 'Optional';

  @override
  String get mermaidWorkspaceOwner => 'Owner';

  @override
  String get mermaidWorkspaceAttribute => 'Attribute';

  @override
  String get mermaidWorkspaceMethod => 'Method';

  @override
  String get mermaidWorkspaceSibling => 'Sibling';

  @override
  String get mermaidWorkspaceLeft => 'Left';

  @override
  String get mermaidWorkspaceRight => 'Right';

  @override
  String get mermaidWorkspaceTop => 'Top';

  @override
  String get mermaidWorkspaceBottom => 'Bottom';

  @override
  String get mermaidWorkspaceDefault => 'Default';

  @override
  String get mermaidWorkspaceForest => 'Forest';

  @override
  String get mermaidWorkspaceNeutral => 'Neutral';

  @override
  String get mermaidWorkspaceDark => 'Dark';

  @override
  String get mermaidWorkspaceLine => 'Line';

  @override
  String get mermaidWorkspaceBar => 'Bar';

  @override
  String get mermaidWorkspaceCommand => 'Command';

  @override
  String get mermaidWorkspaceProcessor => 'Processor';

  @override
  String get mermaidWorkspaceReadmodel => 'Readmodel';

  @override
  String get systemNotificationsTitle => 'System notifications';

  @override
  String get systemNotificationsDescription =>
      'Use system alerts when Stroom is in the background or in-app notifications are off.';

  @override
  String get notificationInboxHeading => 'Unread notifications';

  @override
  String get notificationInboxRead => 'Read';

  @override
  String get notificationInboxReadAll => 'Mark all read';

  @override
  String get notificationInboxOpenTask => 'Open task';

  @override
  String get notificationConversationReplySuccess => 'Assistant replied';

  @override
  String get notificationConversationReplyFailed => 'Reply failed';

  @override
  String get notificationInboxOpenConversation => 'Open conversation';

  @override
  String get notificationInboxOpenResult => 'Open result';

  @override
  String get notificationInboxPreview => 'Preview flow';

  @override
  String get notificationInboxNewItems => 'New notifications';

  @override
  String get notificationSettingsInAppSection => 'In-app notifications';

  @override
  String get notificationSettingsInAppTitle => 'Show task updates in Stroom';

  @override
  String get notificationSettingsInAppDescription =>
      'Keep task updates in the app as an island, floating ball, and unread list.';

  @override
  String get notificationReadArchiveTitle => 'Read archive';

  @override
  String get notificationReadArchiveEmpty => 'No read notifications yet.';

  @override
  String get notificationReadArchiveClear => 'Clear archive';

  @override
  String get notificationReadArchiveClearTitle => 'Clear read archive?';

  @override
  String get notificationReadArchiveClearMessage =>
      'This removes all saved read notification records.';

  @override
  String get notificationReadArchiveCancel => 'Cancel';

  @override
  String get notificationReadArchiveTask => 'Task';

  @override
  String get notificationReadArchiveSynthesis => 'Synthesis';

  @override
  String get notificationReadArchiveCatCatch => 'CatCatch';

  @override
  String get notificationReadArchiveTaskFlow => 'Task flow';

  @override
  String get notificationReadArchiveConversation => 'Conversation';

  @override
  String get notificationReadArchiveUnknown => 'Notification';

  @override
  String get notificationReadArchiveSucceeded => 'Succeeded';

  @override
  String get notificationReadArchiveFailed => 'Failed';

  @override
  String get notificationReadArchiveOpen => 'Open';

  @override
  String get notificationReadArchiveOpenUnavailable =>
      'This notification is no longer available.';

  @override
  String notificationReadArchiveSavedCount(int count) {
    return '$count saved notifications';
  }

  @override
  String get notificationReadArchiveClearFailed =>
      'Could not clear the read archive. Please try again.';

  @override
  String notificationActiveTaskCount(int count) {
    return '$count active tasks';
  }

  @override
  String get assistantMarketLocalTemplates => 'Local templates';

  @override
  String get assistantImportCurrentSkills => 'Current skills';

  @override
  String get assistantImportNewSkills => 'New skills';

  @override
  String get assistantImportNoSkills => 'No skills';

  @override
  String get builtInPromptSearch => 'Search built-in assistants';

  @override
  String get builtInPromptCategoryAll => 'All';

  @override
  String get builtInPromptCategoryProgramming => 'Programming';

  @override
  String get builtInPromptCategoryLanguages => 'Languages';

  @override
  String get builtInPromptCategoryWriting => 'Writing';

  @override
  String get builtInPromptCategoryLearning => 'Learning';

  @override
  String get builtInPromptAlreadyAdded => 'Added';

  @override
  String get builtInPromptCreateCopy => 'Create a copy';

  @override
  String builtInPromptAddedSnackbar(Object name) {
    return 'Added $name';
  }

  @override
  String get builtInPromptAddFailed => 'Could not add assistant. Try again.';

  @override
  String get chatAttachmentTrayExpand => 'Expand attachments';

  @override
  String get chatAttachmentTrayCollapse => 'Collapse attachments';

  @override
  String chatAttachmentTrayImageCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count images',
      one: '$count image',
    );
    return '$_temp0';
  }

  @override
  String chatAttachmentTrayVideoCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count videos',
      one: '$count video',
    );
    return '$_temp0';
  }

  @override
  String chatAttachmentTrayAudioCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count audio files',
      one: '$count audio file',
    );
    return '$_temp0';
  }

  @override
  String chatAttachmentTrayFileCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '$count file',
    );
    return '$_temp0';
  }

  @override
  String chatAttachmentTraySelected(Object count) {
    return 'Selected attachments · $count';
  }

  @override
  String get chatAttachmentDetails => 'Attachment details';

  @override
  String get chatSelectText => 'Select text';

  @override
  String get chatToolRead => 'Read';

  @override
  String get chatToolWrite => 'Write';

  @override
  String get chatToolRun => 'Run';

  @override
  String get chatToolFetch => 'Fetch';

  @override
  String get chatToolUpdateTasks => 'Update tasks';

  @override
  String get chatToolViewTasks => 'View tasks';

  @override
  String chatTurnSteps(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count steps',
      one: '1 step',
    );
    return '$_temp0';
  }

  @override
  String chatTurnTokens(int count, String value) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$value tokens',
      one: '$value token',
    );
    return '$_temp0';
  }

  @override
  String chatTurnToolCalls(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tool calls',
      one: '1 tool call',
    );
    return '$_temp0';
  }

  @override
  String chatTurnMessages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count messages',
      one: '1 message',
    );
    return '$_temp0';
  }

  @override
  String chatTurnThoughts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count thoughts',
      one: '1 thought',
    );
    return '$_temp0';
  }

  @override
  String get chatFavorites => 'Favorites';

  @override
  String get chatNoFavorites =>
      'No favorites yet. Star a model to add it here.';

  @override
  String get chatAllProviders => 'All providers';

  @override
  String get chatAssistants => 'Assistants';

  @override
  String get chatTopics => 'Topics';

  @override
  String get chatManageTopics => 'Manage topics';

  @override
  String get chatAddMenu => 'Attachments and settings';

  @override
  String get chatTopicsPinned => 'Pinned';

  @override
  String get chatTopicsToday => 'Today';

  @override
  String get chatTopicsYesterday => 'Yesterday';

  @override
  String get chatAssistantRail => 'Assistant sidebar';

  @override
  String get chatAssistantNames => 'Assistant names';

  @override
  String get chatDraftUnavailable =>
      'Conversation unavailable. Copy your text before closing.';

  @override
  String get chatSkills => 'Skills';

  @override
  String get chatSkillsClear => 'Clear selected skills';

  @override
  String get skillPickerTitle => 'Choose skills';

  @override
  String get skillPickerSearch => 'Search skills';

  @override
  String get chatReferenceSearch => 'Search skills or tools';

  @override
  String get chatReferenceNoMatches => 'No matching skills or tools.';

  @override
  String skillPickerSelected(int count) {
    return '$count selected';
  }

  @override
  String get skillPickerNew => 'New skill';

  @override
  String get skillPickerManage => 'Manage skills';

  @override
  String get skillPickerEmpty => 'No skills yet. Create one to get started.';

  @override
  String get skillPickerNoMatches => 'No matching skills.';

  @override
  String get skillNameLabel => 'Name';

  @override
  String get skillDescriptionLabel => 'Description';

  @override
  String get skillDescriptionRequired => 'A description is required.';

  @override
  String get skillInstructionsLabel => 'Instructions';

  @override
  String get skillCreateAction => 'Create';

  @override
  String get skillPickerOptions => 'Skill options';

  @override
  String get skillPickerCancel => 'Cancel';

  @override
  String get skillPickerDone => 'Done';

  @override
  String get skillEditTitle => 'Edit skill';

  @override
  String get skillSaveAction => 'Save changes';

  @override
  String skillRevision(int revision) {
    return 'Revision $revision';
  }

  @override
  String get skillDuplicateAction => 'Duplicate';

  @override
  String get skillPickerMissingHelp =>
      'This skill is unavailable in the local library.';

  @override
  String skillUnavailable(String id) {
    return 'Unavailable skill: $id';
  }

  @override
  String get skillImportAction => 'Import skill';

  @override
  String get skillImportPreviewTitle => 'Review skill import';

  @override
  String skillImportConflict(String name) {
    return 'A skill named \"$name\" already exists.';
  }

  @override
  String get skillImportCopyAction => 'Import as a copy';

  @override
  String get skillImportReplaceAction => 'Replace existing skill';

  @override
  String get skillExportAction => 'Export SKILL.md';

  @override
  String get skillDeleteTitle => 'Delete skill';

  @override
  String skillDeleteConfirm(String name) {
    return 'Delete \"$name\"?';
  }

  @override
  String skillDeleteReferenced(String name) {
    return '\"$name\" is used by these assistants:';
  }

  @override
  String get skillDeleteUnlinkNotice =>
      'Deleting leaves an unavailable skill reference in each listed assistant.';

  @override
  String get skillDeleteAction => 'Delete';

  @override
  String get skillBackupSafetyNotice => 'A backup is saved before this change.';

  @override
  String get skillRestoreTitle => 'Restore skill library';

  @override
  String get skillRestoreConfirmTitle => 'Confirm restore';

  @override
  String skillRestoreConfirm(int count) {
    return 'Replace the current library with $count skills from this backup?';
  }

  @override
  String get skillNoBackup => 'No skill library backups are available.';

  @override
  String skillBackupEntry(int index) {
    return 'Backup $index';
  }

  @override
  String get skillOperationFailed => 'Skill operation failed';

  @override
  String get assistantSkillsTitle => 'Skills';

  @override
  String get assistantCapabilitiesTitle => 'Capabilities';

  @override
  String assistantSelectedSkillCount(String count) {
    return '$count selected';
  }

  @override
  String get chatSkillsUnavailable =>
      'Selected skills are no longer available to this assistant.';

  @override
  String get chatSkillsFailed =>
      'Could not load the selected skills. Your draft is still here.';

  @override
  String get chatSkillsTooLong =>
      'Selected skills exceed the request size limit.';

  @override
  String chatSkillsSizeEstimate(int count) {
    return '~$count characters';
  }

  @override
  String get temporaryConversationRetention => 'Temporary chat retention';

  @override
  String get temporaryConversationRetentionDescription =>
      'Temporary chats show a timer capsule as soon as they are enabled. The countdown starts only after you leave the conversation; it is deleted when time runs out.';

  @override
  String get temporaryConversationRetentionPickerTitle =>
      'Temporary chat retention';

  @override
  String get temporaryConversationRetentionResumeDescription =>
      'Returning to a temporary chat pauses the countdown. It resumes with this duration the next time you leave.';

  @override
  String get temporaryConversationDuration5Minutes => '5 minutes';

  @override
  String get temporaryConversationDuration15Minutes => '15 minutes';

  @override
  String get temporaryConversationDuration30Minutes => '30 minutes';

  @override
  String get temporaryConversationDuration1Hour => '1 hour';

  @override
  String get temporaryConversationDuration24Hours => '24 hours';

  @override
  String get settingsSearchHint => 'Search settings';

  @override
  String get capabilitiesSettingsTitle => 'Capabilities';

  @override
  String get settingsGroupGeneral => 'General';

  @override
  String get settingsGroupModelConversation => 'Models & Conversation';

  @override
  String get settingsGroupDataApp => 'Data & App';

  @override
  String get settingsDestinationNotificationsBackground =>
      'Notifications & Background';

  @override
  String get settingsDestinationProviderSettings => 'Provider Settings';

  @override
  String get settingsDestinationSystemAssistantContext =>
      'System Assistant & Context';

  @override
  String get settingsDestinationDataPrivacy => 'Data & Privacy';

  @override
  String get settingsDestinationAbout => 'About Stroom';

  @override
  String get providerSearchServicesAndTools => 'Search services and tools';

  @override
  String get providerClearSearch => 'Clear search';

  @override
  String get providerManageGroups => 'Manage groups';

  @override
  String providerSearchGroupSummary(int count) {
    return '$count tools · web search and search services';
  }

  @override
  String providerMcpGroupSummary(int count) {
    return '$count services';
  }

  @override
  String get providerTodoToolTitle => 'To-do';

  @override
  String get capabilitiesPageTitle => 'Capabilities';

  @override
  String get capabilitiesSkillsTab => 'Skills';

  @override
  String get capabilitiesToolsTab => 'Tools';

  @override
  String get capabilitiesBuiltInSection => 'Built-in skills';

  @override
  String get capabilitiesMySkillsSection => 'My skills';

  @override
  String get capabilitiesGlobalSkills => 'Skills enabled globally';

  @override
  String get capabilitiesNewSkillsDefaultAll =>
      'New skills are enabled for all assistants by default.';

  @override
  String get capabilitiesIntelligentUiDescription =>
      'Create interactive charts, forms and demos on demand.';

  @override
  String get capabilitiesAllAssistants => 'Available to all assistants';

  @override
  String get capabilitiesManageAssistants => 'Manage assistant permissions';

  @override
  String get capabilitiesAssistantAccessSubtitle =>
      'Follow global permissions unless disabled here.';

  @override
  String get capabilitiesMcpServices => 'Services';

  @override
  String get capabilitiesRestoreGlobal => 'Restore global settings';

  @override
  String get capabilitiesResetAssistant => 'Restore assistant defaults';

  @override
  String capabilitiesAssistantUsage(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count assistants',
      one: '1 assistant',
      zero: 'no assistants',
    );
    return '$_temp0';
  }

  @override
  String get capabilitiesAssistantScope => 'Assistant scope';

  @override
  String get capabilitiesAssistantFollowGlobal => 'Follows global settings';

  @override
  String get capabilitiesAssistantEnabled => 'Enabled for this assistant';

  @override
  String get capabilitiesAssistantDisabled => 'Disabled for this assistant';

  @override
  String get capabilitiesDisabledGlobally => 'Disabled globally';

  @override
  String skillLoadedLabel(String name) {
    return 'Loaded skill · $name';
  }

  @override
  String skillFailedLabel(String name) {
    return 'Skill loading failed · $name';
  }

  @override
  String get chatJumpTitle => 'Jump';

  @override
  String get chatJumpMessages => 'Messages';

  @override
  String get chatJumpParagraphs => 'Headings';

  @override
  String get chatJumpNoHeadings => 'This message has no headings';

  @override
  String get chatJumpAll => 'All';

  @override
  String get chatJumpUser => 'User';

  @override
  String get chatJumpAssistant => 'Assistant';

  @override
  String get chatJumpFirst => 'First message';

  @override
  String get chatJumpMessageStart => 'Message start';

  @override
  String get chatJumpPrevious => 'Previous message';

  @override
  String get chatJumpNext => 'Next message';

  @override
  String get chatJumpLast => 'Last message';

  @override
  String get chatJumpLoadFailed => 'Could not load message history. Try again.';

  @override
  String get chatNoTextMessage => 'No text';

  @override
  String get homeToolsGridView => 'Grid view';

  @override
  String get homeToolsListView => 'List view';

  @override
  String get homeOcrDescription => 'Read text from photos and scans';

  @override
  String get homeAsrDescription => 'Transcribe audio recordings';

  @override
  String get homeWebDownloadDescription =>
      'Download video or audio from a web page';

  @override
  String get homeAudioSeparationDescription =>
      'Extract the soundtrack from a video';

  @override
  String get homeTtsDescription => 'Read written text aloud';

  @override
  String get homeChartsDescription => 'Build diagrams with Mermaid';

  @override
  String get homeMathDescription => 'Plot functions on a graph';

  @override
  String get homeAnkiDescription => 'Review cards with spaced repetition';

  @override
  String get cameraCaptureSettings => 'Photo capture';

  @override
  String get cameraCaptureStroom => 'Stroom camera';

  @override
  String get cameraCaptureStroomDescription =>
      'Capture inside the current screen';

  @override
  String get cameraCaptureSystem => 'System camera';

  @override
  String get cameraCaptureSystemDescription =>
      'Open the camera app on your device';

  @override
  String get cameraCaptureAppliesTo =>
      'This choice applies to chat, Gallery, and text recognition.';

  @override
  String get inlineCameraUnavailable => 'Camera unavailable';

  @override
  String get inlineCameraOpenSystem => 'Open system camera';

  @override
  String get inlineCameraFlash => 'Flash';

  @override
  String get inlineCameraSwitch => 'Switch camera';

  @override
  String get inlineCameraCloseOptions => 'Close camera options';

  @override
  String get inlineCameraBack => 'Back';

  @override
  String get inlineCameraTakePhoto => 'Take photo';

  @override
  String get inlineCameraMoreOptions => 'More camera options';

  @override
  String get cameraCaptureSaveFailed => 'Could not save camera preference.';

  @override
  String get assistantRemoteCatalogTitle => 'Connect remote assistants';

  @override
  String get assistantImportDirectFileTitle => 'Import assistant file';

  @override
  String get assistantImportDirectFileUrlLabel => 'Assistant file URL';

  @override
  String get assistantImportDirectFileAction => 'Import file';

  @override
  String get assistantRemoteCatalogUrlHint => 'https://…/catalog.json';

  @override
  String get assistantImportDirectFileUrlHint => 'https://…/assistant.json';

  @override
  String get assistantImportUrlLabel => 'Catalog or assistant file URL';

  @override
  String get assistantImportAutomaticUpdates => 'Automatic updates';

  @override
  String get assistantImportAutomaticUpdatesHint =>
      'Check for updates to imported assistants.';

  @override
  String get assistantUpdateSubscription => 'Subscribe to assistant updates';

  @override
  String get assistantCheckForUpdates => 'Check for updates';

  @override
  String get assistantRestorePreviousVersion => 'Restore previous version';

  @override
  String get assistantUpdatePreferenceSaveFailed =>
      'Could not save update preference';

  @override
  String get assistantRestoreSaveFailed =>
      'Could not save the restored assistant version';

  @override
  String get assistantPreviousVersionRestored => 'Previous version restored';

  @override
  String get assistantImportSafetyReview => 'Safety review';

  @override
  String get assistantImportSafetyReviewHint =>
      'Review prompts with the configured model; API usage may apply.';

  @override
  String get assistantImportFileSection => 'Direct assistant file URL';

  @override
  String get assistantImportLoadCatalog => 'Read catalog';

  @override
  String get assistantImportFileAction => 'Import assistant file';

  @override
  String get assistantGoToChat => 'Go to chat';

  @override
  String get assistantMarketAdded => 'Assistant added';

  @override
  String get assistantMarketGoToChat => 'Go to chat';

  @override
  String get assistantMarketRetry => 'Retry';

  @override
  String get assistantMarketSearchOfficial => 'Search official assistants';

  @override
  String get assistantMarketRefreshCatalog => 'Refresh catalog';

  @override
  String get assistantMarketUnavailable =>
      'Official assistants are unavailable';

  @override
  String get assistantMarketNoMatches => 'No matching assistants';

  @override
  String get assistantMarketPromptPreview => 'Prompt preview';

  @override
  String get assistantMarketAddAssistant => 'Add assistant';

  @override
  String get assistantImportPasteLink => 'Paste link';

  @override
  String get assistantImportPasteHelp =>
      'Paste one assistant HTTPS link, then preview it before adding.';

  @override
  String get assistantImportWebLimit =>
      'The web app supports the official catalog only. Direct links are available on desktop and mobile.';

  @override
  String get assistantImportPreviewAssistant => 'Preview assistant';

  @override
  String get assistantImportAlreadyCurrent =>
      'This assistant is already at this version or newer.';

  @override
  String get assistantImportReviewUpdate => 'Review assistant update';

  @override
  String get assistantImportCurrentPrompt => 'Current prompt';

  @override
  String get assistantImportNewPrompt => 'New prompt';

  @override
  String get assistantImportUpdateAction => 'Update';

  @override
  String get assistantImportUpdateFailed =>
      'Could not update assistant. Try again.';

  @override
  String get assistantImportAdded => 'Assistant added';

  @override
  String get assistantImportFormatGuide => 'View file format example';

  @override
  String get assistantImportFormatTitle => 'Assistant file format';

  @override
  String get assistantImportStep1Title => 'Create the assistant file';

  @override
  String get assistantImportStep1Description =>
      'Create one Markdown file for each assistant.';

  @override
  String get assistantImportStep2Title => 'Publish the HTTPS link';

  @override
  String get assistantImportStep2Description =>
      'Use a public HTTPS URL that opens directly to the file contents.';

  @override
  String get assistantImportStep3Title => 'Publish an update';

  @override
  String get assistantImportStep3Description =>
      'Keep the URL and id stable. Increase version when you publish a change.';

  @override
  String get assistantImportExampleCopied => 'Example copied';

  @override
  String get assistantImportCopyExample => 'Copy example';

  @override
  String get assistantImportFullPrompt => 'Full prompt';

  @override
  String get assistantImportSeeFullPrompt => 'See full prompt';

  @override
  String get assistantImportSkillsLabel => 'Skills';

  @override
  String get assistantImportSubscribeTitle => 'Subscribe to assistant updates';

  @override
  String get assistantImportSubscribeDescription =>
      'Notify me when a new version is available; I will confirm updates.';

  @override
  String get assistantMarketCachedFailure =>
      'Showing the cached catalog; refresh failed.';

  @override
  String get llmCliLogin => 'Sign in with browser';

  @override
  String get llmWebsiteImportGuide =>
      'Sign in with the built-in browser and check the account. If Import is available, use it and save here. You can also enter credentials manually.';

  @override
  String get llmWebsiteImported =>
      'Sign-in details imported. Check the account and save.';

  @override
  String get llmWebsiteManualReturn =>
      'After signing in, return here to enter your credentials manually and save.';

  @override
  String llmAccountAuthSource(Object source) {
    return 'Authentication source: $source';
  }

  @override
  String get llmAccountUiAWSCredentials => 'AWS Credentials JSON';

  @override
  String get llmAccountUiAuthenticationMethod => 'Authentication method';

  @override
  String get llmAccountUiCheckZed => 'Check Zed Keychain?';

  @override
  String get llmAccountUiCredentialsNot =>
      'Credentials not imported. The keychain item might have been changed, access was denied, or secure storage is unavailable.';

  @override
  String get llmAccountUiCredentialsText => 'Credentials';

  @override
  String get llmChangeProvider => 'Change';

  @override
  String get llmAccountUiLegacyOAuth => 'Legacy OAuth (not supported)';

  @override
  String get llmAccountUiLogIn => 'Log in to Trae SOLO within Stroom';

  @override
  String get llmAccountUiLoginCallbacks =>
      'Login callbacks are only received locally and written to the secure credential store; no callback addresses or browsing history are saved.';

  @override
  String get llmAccountUiLoginMeta => 'Login Meta Muse Code';

  @override
  String get llmAccountUiLoginTo => 'Login to Kimi Code CLI';

  @override
  String get llmAccountUiLoginToKilo => 'Login to Kilo Code';

  @override
  String get llmAccountUiMetaMuseOAuth =>
      'Meta Muse OAuth only opens the model directory obtained by the subscription account from the API.';

  @override
  String get llmAccountUiPleaseEnterYourCredentials =>
      'Please enter your credentials.';

  @override
  String get llmAccountUiProviderText => 'provider';

  @override
  String get llmAccountUiQoderOAuth =>
      'Qoder OAuth requires the service administrator to provide the complete OAuth authorize, token, user-info URL, and client credentials. Only the DashScope API key and sensitive OAuth credentials are saved in platform secure storage after authorization; browser cookies are not used. Refresh grant is not defined upstream; please reauthorize if credentials expire.';

  @override
  String get llmAccountUiReAuthentication => 'Re-authentication required';

  @override
  String get llmAccountUiReauthenticateThe =>
      'Reauthenticate the standalone CLI login configuration for this account.';

  @override
  String get llmAccountUiServiceProvider => 'Service provider default';

  @override
  String get llmAccountUiThisAuthentication =>
      'This authentication method does not require entering credentials';

  @override
  String get llmAccountUiUpstreamAuthentication =>
      'Upstream authentication failed';

  @override
  String get llmAccountUiXAIOAuth =>
      'xAI OAuth only opens the model directory obtained by the account from the API.';

  @override
  String get llmAmazonQOAuthPrerequisites =>
      'Import AWS Builder ID OAuth credential JSON with a refresh_token; access_token, clientId, and clientSecret are optional. If client credentials are missing, Stroom registers a client through AWS OIDC to refresh the token. Tokens go directly to secure storage; browser cookies are not read. Supported regions: us-east-1 and eu-central-1.';

  @override
  String get llmAuthenticationMethodLabel => 'Authentication method';

  @override
  String llmAuthorizationSource(Object source) {
    return 'Authorization source: $source';
  }

  @override
  String get llmCheckZedKeychain => 'Check Zed keychain?';

  @override
  String llmConfirmDeleteAccountWithOAuth(String account) {
    return 'Delete “$account”, revoke its OAuth authorization, and remove the account from model groups?';
  }

  @override
  String get llmDevinReauthSubtitle =>
      'Reauthenticate this account’s separate CLI sign-in.';

  @override
  String get llmDevinReauthTitle => 'Sign in to the official Devin CLI again';

  @override
  String get llmGitlabOAuthPrerequisites =>
      'GitLab Duo OAuth requires a registered GitLab application with callback http://localhost:20128/callback and ai_features read_user permission. Enter its client ID and, when required by the app type, its client secret. Tokens are stored securely and refreshed when supported. A PAT can be selected separately.';

  @override
  String get llmGoogleOAuthPrerequisites =>
      'This uses Google Generative Language API OAuth. It requires a Google Cloud project you manage, the Generative Language API enabled, and a configured Desktop OAuth client. Requests are billed to that project; this does not use Code Assist or AI Studio web sign-in.';

  @override
  String llmImportCredentialsConfirmTitle(Object provider) {
    return 'Import $provider credentials?';
  }

  @override
  String llmImportStoppedAfterCredentialFailure(int count) {
    return 'Imported $count account(s). Remaining credentials were not imported because the keychain item changed, access was denied, or secure storage is unavailable.';
  }

  @override
  String get llmImportZedCredentials => 'Import API credentials from Zed';

  @override
  String get llmKeepOAuthClientSecretHelp =>
      'Stored only in secure platform storage; leave empty to keep the current OAuth client secret.';

  @override
  String get llmOAuthBrowserChoiceTitle => 'Choose sign-in browser';

  @override
  String get llmOAuthBrowserInApp => 'Built-in browser';

  @override
  String get llmOAuthBrowserSystem => 'System browser';

  @override
  String get llmGoogleOAuthBilling =>
      'Requests are billed to your Google Cloud project. Personal subscriptions do not apply.';

  @override
  String get llmGoogleOAuthSetup => 'Google OAuth setup';

  @override
  String llmOAuthGuideTitle(Object provider) {
    return 'Connect $provider';
  }

  @override
  String get llmOAuthGuideStepOne => 'Open the authorization page.';

  @override
  String get llmOAuthGuideStepTwo =>
      'Sign in and approve access on this same device. Keep Stroom open.';

  @override
  String get llmOAuthGuideStepThree =>
      'Stroom waits for and validates the callback, then saves the account automatically.';

  @override
  String get llmOAuthGuideWaiting => 'Waiting for authorization…';

  @override
  String get llmOAuthSystemOnly =>
      'In-app sign-in is unavailable. Use the system browser.';

  @override
  String get llmOAuthCopyLink => 'Copy sign-in link';

  @override
  String get llmOAuthGuideTroubleshootTitle =>
      'If authorization does not return';

  @override
  String get llmOAuthGuideTroubleshoot =>
      'Use the same device and leave Stroom open while you sign in. You can reopen the authorization page. If it fails, cancel and start authorization again from the account editor; the existing account is kept.';

  @override
  String get llmOAuthGuideOpenAction => 'Open authorization';

  @override
  String get llmOAuthGuideOpenAgain => 'Open again';

  @override
  String get llmOAuthGuideOpenFailed =>
      'Could not open the system browser. Try again or cancel.';

  @override
  String get llmOAuthGuideInAppSteps =>
      'Open the authorization page in Stroom.\nSign in and approve access on this device. Keep Stroom open.\nStroom checks the callback and saves the account automatically.';

  @override
  String get llmOAuthGuideOpenInApp => 'Open in Stroom';

  @override
  String get llmOAuthGuideChatGpt =>
      'This connects with your ChatGPT plan. Model access and usage limits follow that plan.';

  @override
  String get llmOAuthGuideGoogle =>
      'Use a Google Cloud project you manage, enable the Generative Language API, and provide a Desktop OAuth client. Requests are billed to that project.';

  @override
  String get llmOAuthGuideGitLab =>
      'Register a GitLab OAuth application with callback http://localhost:20128/callback and scopes ai_features read_user. Enter its client ID and, when required, client secret.';

  @override
  String get llmOAuthGuideQoder =>
      'Ask your Qoder service administrator for the authorization, token, user-info URLs, client ID, and client secret required by setup.';

  @override
  String llmOAuthInstructions(Object provider) {
    return 'Open $provider authorization and enter the code below. Stroom saves the account after authorization.';
  }

  @override
  String llmOAuthLimitationSaveMessage(String limitation) {
    return '$limitation\nSelect a supported authentication method before saving this account.';
  }

  @override
  String llmOpenProviderAuthorization(Object provider) {
    return 'Open $provider';
  }

  @override
  String llmProviderAuthorizationFailed(String provider) {
    return '$provider authorization failed. Please start sign-in again.';
  }

  @override
  String llmProviderCredential(String provider) {
    return 'Credentials provided by $provider';
  }

  @override
  String llmProviderEnterpriseCredentials(String provider) {
    return 'Enterprise credentials provided by $provider';
  }

  @override
  String get llmProviderPresetLabel => 'Provider preset';

  @override
  String llmProviderSessionToken(String provider) {
    return 'Session token provided by $provider';
  }

  @override
  String get llmPublicOauthClientSecretHelp =>
      'Stored only in secure platform storage; public clients may leave this empty.';

  @override
  String get llmReauthorize => 'Reauthorize';

  @override
  String get llmRouteDecisionRequestAuthentication =>
      'Upstream rejected the authentication';

  @override
  String llmSignInProvider(Object provider) {
    return 'Sign in to $provider';
  }

  @override
  String get llmSupportedAuthRequired =>
      'Choose a supported authentication method before saving this account.';

  @override
  String get traeAuthorizationLoadError =>
      'Could not load the sign-in page. Cancel and try again.';

  @override
  String get traeAuthorizationTitle => 'Connect Trae SOLO';

  @override
  String get llmAccountUiEditCredentials => 'Update API credentials';

  @override
  String get providerSetupTitle => 'Add an AI provider';

  @override
  String get providerSetupDescription =>
      'Choose a supported API, then enter its endpoint and, if needed, its API key.';

  @override
  String get providerSetupChooseProvider => 'Choose a provider';

  @override
  String get providerSetupSearchProviders => 'Search providers';

  @override
  String get providerSetupFilterAll => 'All';

  @override
  String get providerSetupCustomEndpoint => 'Custom endpoint';

  @override
  String get providerSetupNoProviders => 'No providers match your search.';

  @override
  String get providerSetupFilterOpenAi => 'OpenAI Chat';

  @override
  String get providerSetupFilterAnthropic => 'Anthropic Messages';

  @override
  String get providerSetupFilterResponses => 'Responses API';

  @override
  String get llmAccountUiAuthUnavailable => 'Unavailable';

  @override
  String get llmSearchProvidersAndPresets =>
      'Search providers or sign-in methods';

  @override
  String llmDeviceAuthorizationTitle(String provider) {
    return 'Connect $provider';
  }

  @override
  String llmDeviceAuthorizationCompleteLink(String provider) {
    return 'Open the $provider link; it may fill in the code automatically.';
  }

  @override
  String llmDeviceAuthorizationPasteCode(String provider) {
    return 'Open $provider verification and enter this code.';
  }

  @override
  String get llmDeviceAuthorizationCopyCode => 'Copy code';

  @override
  String get llmDeviceAuthorizationCodeCopied => 'Verification code copied.';

  @override
  String get llmDeviceAuthorizationCopyFailed =>
      'Could not copy the code. Select it above and copy it manually.';

  @override
  String llmDeviceAuthorizationExpiresIn(String time) {
    return 'Code expires in $time';
  }

  @override
  String get llmDeviceAuthorizationExpiryUnavailable =>
      'The provider does not publish a code expiry. Keep this dialog open; cancel and start again if approval stops responding.';

  @override
  String llmDeviceAuthorizationWaiting(String provider) {
    return 'Waiting for $provider…';
  }

  @override
  String get llmDeviceAuthorizationExpired =>
      'This code has expired. Start a new authorization to get another code.';

  @override
  String get llmDeviceAuthorizationRetry => 'Get a new code';

  @override
  String get llmDeviceAuthorizationOpenFailed =>
      'Could not open the verification page. Try the other browser option or copy the code.';

  @override
  String llmDeviceAuthorizationOpenInApp(String provider) {
    return 'Open $provider in Stroom';
  }

  @override
  String llmDeviceAuthorizationOpenSystem(String provider) {
    return 'Open $provider in system browser';
  }

  @override
  String get llmDeviceAuthorizationInAppShort => 'In Stroom';

  @override
  String get llmDeviceAuthorizationSystemBrowserShort => 'System browser';

  @override
  String llmDeviceAuthorizationApproveStep(String provider) {
    return 'Sign in to $provider and approve access; enter the code if asked.';
  }

  @override
  String get llmDeviceAuthorizationFinishStep =>
      'Stroom checks for approval and saves the account automatically.';

  @override
  String llmDeviceAuthorizationFinishing(String provider) {
    return 'Approval received. Finishing $provider setup…';
  }

  @override
  String llmDeviceAuthorizationLinuxBrowserFailed(String provider) {
    return 'Could not open $provider. Set a default system browser, then retry or copy the code.';
  }

  @override
  String llmAccountGuideGetCredential(String provider, String authentication) {
    return 'Get the required $authentication for $provider from its official account console. Confirm the API is enabled and the credential has model access.';
  }

  @override
  String get llmAccountGuideOAuth =>
      'For a new account, save to start provider authorization and follow the sign-in prompt. Existing authorization is reused; repeat it only if it expires or its configuration changes.';

  @override
  String get llmAccountGuideNoCredential =>
      'This authentication mode needs no credential. Confirm that the provider allows access without one.';

  @override
  String get llmAccountGuideCustomNoAuth =>
      'Enter the service base URL below. Use this option only if the service accepts requests without an API key.';

  @override
  String get llmAccountGuideCustomCredential =>
      'Get the API key from the operator of the service at the configured endpoint.';

  @override
  String get providerSurfacesBack => 'Back';

  @override
  String get providerSurfacesAdd => 'Add';

  @override
  String get providerSurfacesProviders => 'Providers';

  @override
  String get providerSurfacesModels => 'Models';

  @override
  String get providerSurfacesClear => 'Clear search';

  @override
  String get providerSurfacesSearchProviders => 'Search providers';

  @override
  String get providerSurfacesSearchModels => 'Search models';

  @override
  String get providerSurfacesNoResults => 'No results found';

  @override
  String providerSurfacesAccountCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count accounts',
      one: '1 account',
      zero: 'No accounts',
    );
    return '$_temp0';
  }

  @override
  String providerSurfacesModelCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count models',
      one: '1 model',
      zero: 'No models',
    );
    return '$_temp0';
  }

  @override
  String get providerSurfacesAccountActions => 'Account actions';

  @override
  String get providerSurfacesManageGroups => 'Manage model groups';

  @override
  String get providerSurfacesReuseAccount => 'Reuse an existing account';

  @override
  String providerSurfacesAvailableAccounts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count available accounts',
      one: '1 available account',
    );
    return '$_temp0';
  }

  @override
  String get providerSurfacesChooseAccount => 'Choose an account';

  @override
  String get providerSurfacesClose => 'Close';

  @override
  String get providerSurfacesSearchAccounts => 'Search account names';

  @override
  String get providerSurfacesNoAccountsFound => 'No matching accounts found';

  @override
  String get providerSurfacesAccountName => 'Account name';

  @override
  String get providerSurfacesApiKey => 'API key';

  @override
  String get providerSurfacesServiceUrl => 'Service URL';

  @override
  String get providerSurfacesProtocol => 'Protocol';

  @override
  String get providerSurfacesHideKey => 'Hide API key';

  @override
  String get providerSurfacesShowKey => 'Show API key';

  @override
  String get providerSurfacesAccountNameHint => 'e.g. My account';

  @override
  String get providerSurfacesApiKeyHint => 'Paste an API key';

  @override
  String get providerSurfacesServiceUrlHint => 'https://api.example.com/v1';

  @override
  String get providerSurfacesRevealUnavailable => 'API key cannot be revealed';

  @override
  String mediaProviderAddAccount(String brand) {
    return 'Add $brand account';
  }

  @override
  String mediaProviderEditAccount(String brand) {
    return 'Edit $brand account';
  }

  @override
  String mediaProviderAccountService(String service) {
    return 'Account and $service service';
  }

  @override
  String get mediaProviderProtocolOcr => 'OpenAI Chat Completions';

  @override
  String get mediaProviderProtocolAsr => 'OpenAI Audio Transcriptions';

  @override
  String get mediaProviderProtocolTts => 'OpenAI Audio Speech';

  @override
  String get mediaProviderAdvancedSettings => 'Advanced settings';

  @override
  String get mediaProviderReplaceCredential => 'Replace API key';

  @override
  String get mediaProviderRequiredFields =>
      'Enter an account name and a complete API endpoint.';

  @override
  String get mediaProviderSaveFailed =>
      'Could not save the account configuration. Try again.';

  @override
  String get mediaProviderConfirmDestinationTitle =>
      'Confirm service destination';

  @override
  String mediaProviderConfirmDestinationMessage(String origin) {
    return 'Stroom will send requests and, if provided, the API key to this service origin:\n$origin\nContinue only if you trust it.';
  }

  @override
  String get mediaProviderRotateCredentialTitle => 'Replace shared API key';

  @override
  String mediaProviderRotateCredentialMessage(int count, String services) {
    return 'This changes the API key used by $count linked services: $services.';
  }

  @override
  String get mediaProviderConfirmButton => 'Continue';

  @override
  String get mediaProviderTestSucceeded => 'Connection test succeeded';

  @override
  String get mediaProviderTestFailed => 'Connection test failed';

  @override
  String get mediaProviderNoCredential => 'No API key';

  @override
  String get llmRouteSignIn => 'Sign in';

  @override
  String get llmRouteImport => 'Import';

  @override
  String get llmRouteGateway => 'Gateway';

  @override
  String get llmRouteWorkAccount =>
      'Work or school account with a Copilot license. Grants offline access to mail, chats, channels, people, sites, transcripts and external items. Each message creates a retained conversation.';

  @override
  String get llmWebCookieHint =>
      'Browsers prevent web apps from setting the Cookie header. Add this account in the mobile or desktop app.';

  @override
  String get llmNotionRetention =>
      'Each message saves a new conversation in your Notion workspace.';

  @override
  String get llmPersonalSubscription => 'Personal subscription';

  @override
  String get llmPersonalUnavailable =>
      'Personal sign-in is unavailable in this version. An API key cannot renew this account.';

  @override
  String get llmApiKeyBillingNotice =>
      'This key uses API quota and may incur charges. It does not sign you in to your personal chat account.';

  @override
  String get llmPoeClientId => 'Poe Client ID';

  @override
  String get llmPoePoints =>
      'Uses your Poe points. You can also enter a key manually.';

  @override
  String get llmPoeClientHelp =>
      'Choose Create client on Poe, then paste the Client ID below. No client secret is needed.';

  @override
  String get llmLoopbackUnavailable =>
      'Web cannot receive the localhost callback. Sign in using the Stroom app.';

  @override
  String get llmEmbeddedUnavailable =>
      'In-app sign-in is unavailable on this device.';

  @override
  String llmSubscriptionGateway(Object name) {
    return '$name subscription gateway';
  }

  @override
  String get llmSubscriptionGatewayGuide =>
      'Use a trusted server already connected to your account. Check billing there. Enter only the gateway key, never cookies or account tokens.';

  @override
  String get llmGatewayKey => 'Gateway key';

  @override
  String get llmGatewaySetup =>
      'Use a reachable HTTPS /v1 URL. Localhost means this device. On Web, allow the Stroom origin via CORS and avoid redirects. Disable paid fallback on the server. A listed model does not guarantee subscription access or quota.';

  @override
  String get llmClaudeCliGuide =>
      'Install native Claude Code in ~/.local/bin. Sign in through your default browser, then save. Text only, shared with your local Claude account.';

  @override
  String get llmAgyGuide =>
      'Install agy in ~/.local/bin. Sign in through your default browser, then save. Text only, shared across Antigravity entries.';

  @override
  String get llmCodeAssistGuide =>
      'Code Assist requires interactive Google sign-in in a desktop terminal. Text only.';

  @override
  String get llmGeminiCookieScope =>
      'These cookies may also grant access to other Google services. Stroom sends them only to gemini.google.com.';

  @override
  String get llmTwinMindRecovery =>
      'Use a refresh token for the same Firebase project and user. If the old credential cannot identify the user, add a new account.';

  @override
  String get llmCliWaiting => 'Complete sign-in in your browser…';

  @override
  String get llmCliDesktop =>
      'Local CLI sign-in requires Windows, macOS or Linux.';

  @override
  String get llmCliHelp => 'Show setup steps';

  @override
  String get llmCliSteps =>
      '1. Install Node 24 in ~/.local/bin and Gemini CLI 0.74.0 under ~/.stroom-gemini (see docs/google-cli.md).\n2. Open a fresh terminal (PowerShell on Windows) outside any project and paste the command.\n3. Choose Login with Google and follow the prompts. Close the terminal, check the CLI and save.';

  @override
  String get llmCliCopy => 'Copy login command';

  @override
  String get llmCliCopied => 'Command copied';

  @override
  String get llmCliFailed =>
      'Check the official installation and login, then try again.';

  @override
  String get llmCliCancel => 'Cancel sign-in';

  @override
  String get llmCliSuccess => 'Signed in. Save the account to use it.';

  @override
  String get llmClaudeCliChecking => 'Checking Claude Code sign-in…';

  @override
  String get llmClaudeCliCheck => 'Check Claude Code sign-in';

  @override
  String get llmClaudeCliReady => 'Claude Code is signed in.';

  @override
  String get llmCodingPlan => 'Coding Plan';

  @override
  String get llmApiRegion => 'API region';

  @override
  String get llmDomesticRegion => 'China';

  @override
  String get llmInternationalRegion => 'International';

  @override
  String get llmAccountAdd => 'Add account';

  @override
  String get llmAccountCapabilitySupported => 'Supported';

  @override
  String get llmAccountCapabilityUnknown => 'Unknown';

  @override
  String get llmAccountCapabilityUnsupported => 'Unsupported';

  @override
  String get llmAccountEditTitleEdit => 'Edit LLM account';

  @override
  String get llmAccountEmpty => 'No LLM accounts yet.';

  @override
  String get llmAccountForThisRequest => 'Account for this request';

  @override
  String get llmAccountOverrideFallbackNotice =>
      'The selected account is preferred for this turn. If it cannot be used, the model group may send the conversation and tool results to another member account.';

  @override
  String llmAccountGroupUsageSummary(String usage) {
    return 'Local model-group usage: $usage';
  }

  @override
  String get llmAccountLabel => 'Account';

  @override
  String get llmAccountMetricUnitUnknown => 'Unknown unit';

  @override
  String get llmAccountName => 'Account name';

  @override
  String llmAccountRecentError(Object error) {
    return 'Recent error: $error';
  }

  @override
  String get llmAccountRemainingQuotaLabel => 'Remaining quota:';

  @override
  String get llmAccountUiACPDoes =>
      'ACP does not provide a stable model catalog; use the official CLI\'s current default model.';

  @override
  String get llmAccountUiAIHorde => 'AI Horde uses fixed HTTPS Chat endpoint';

  @override
  String get llmAccountUiAIHordeAPI => 'AI Horde API Key (optional priority)';

  @override
  String get llmAccountUiAIHordeS =>
      'AI Horde\'s anonymous key or priority API Key is only sent to its fixed chat service endpoint.';

  @override
  String get llmAccountUiAPIKeys =>
      'API Keys can be added as multiple independent connections and polled through model groups. Anonymous mode only displays and calls confirmed free models; the account directory is not used.';

  @override
  String get llmAccountUiAWSAccess =>
      'AWS Access + Secret Key (Session Token optional)';

  @override
  String get llmAccountUiAWSBedrock =>
      'AWS Bedrock user-supplied static credentials';

  @override
  String get llmAccountUiAWSBuilder => 'AWS Builder ID OAuth Credentials JSON';

  @override
  String get llmAccountUiAWSDefault => 'AWS default credential chain';

  @override
  String get llmAccountUiAbilityUnknown => 'Ability unknown';

  @override
  String get llmAccountUiAbilityValues =>
      'Ability values can only be true or false.';

  @override
  String get llmAccountUiAccountAnd => 'Account and upstream model';

  @override
  String get llmAccountUiAccountDeletion => 'Account deletion failed.';

  @override
  String get llmAccountUiAccountSaving =>
      'Account saving failed. Please check your account information and secure storage status.';

  @override
  String get llmAccountUiAccountsCan =>
      'Accounts can participate in their model group routing.';

  @override
  String get llmAccountUiAddModel => 'Add model group';

  @override
  String get llmAccountUiAmazonQ => 'Amazon Q Developer Region';

  @override
  String get llmAccountUiAnonymousFree => 'Anonymous (free models only)';

  @override
  String get llmAccountUiAnonymousMode =>
      'Anonymous mode only allows openrouter/free. After connecting the account, you can use the models in the account directory.';

  @override
  String get llmAccountUiAuggieCLI =>
      'Auggie CLI model list did not return catalog; fixed model catalog retained.';

  @override
  String get llmAccountUiAuggieCLIIs => 'Auggie CLI is installed and running.';

  @override
  String get llmAccountUiAvailableModels =>
      'Available models depend on Openference account plan; offline model catalog does not imply authorization.';

  @override
  String get llmAccountUiCalendarTime => 'calendar time zone';

  @override
  String get llmAccountUiCalendarWindow => 'calendar window';

  @override
  String get llmAccountUiChatAdapterDoes =>
      'ChatAdapter does not currently support this connector.';

  @override
  String get llmAccountUiChatAdapterDoesNot =>
      'ChatAdapter does not currently support this connector; after saving, the account\'s model group will not appear in the chat and Task Flow model selectors.';

  @override
  String get llmAccountUiCheckLocal => 'Check local Codex CLI login status';

  @override
  String get llmAccountUiClineUses => 'Cline uses fixed service endpoints';

  @override
  String get llmAccountUiCloudflareWorkers =>
      'Cloudflare Workers AI only provides a catalog of verified fixed models.';

  @override
  String get llmAccountUiCodeBuddyDomestic => 'CodeBuddy Domestic Device OAuth';

  @override
  String get llmAccountUiCodeBuddyInternational =>
      'CodeBuddy International Device OAuth';

  @override
  String get llmAccountUiCodeReview => 'Code review quota remaining';

  @override
  String get llmAccountUiCodexCLI => 'Codex CLI is logged in and ready to run.';

  @override
  String get llmAccountUiCommandCode =>
      'Command Code model capabilities can only be declared by upstream directories.';

  @override
  String get llmAccountUiConcurrencyLimit => 'Concurrency limit';

  @override
  String get llmAccountUiConnectionStatus => 'Connection status unknown';

  @override
  String get llmAccountUiConnectionStatusText => 'connection status';

  @override
  String get llmAccountUiCopyThe =>
      'Copy the full path to the devin executable file from the official Devin installation location.';

  @override
  String get llmAccountUiCurrentModel => 'Current model group';

  @override
  String get llmAccountUiCustomOpenAI => 'Custom OpenAI compatible endpoint';

  @override
  String get llmAccountUiDailyQuota => 'Daily quota remaining';

  @override
  String get llmAccountUiDailyText => 'daily';

  @override
  String get llmAccountUiDayWindow => 'day window';

  @override
  String get llmAccountUiDefaultAPI => 'Default API protocol';

  @override
  String get llmAccountUiDeleteModel => 'Delete model group';

  @override
  String get llmAccountUiEachCline =>
      'Each Cline API Key needs to be saved as an independent account. The model catalog is refreshed separately by Cline or ClinePass; the catalog itself does not mean that the account has subscription authorization.';

  @override
  String get llmAccountUiEndpointAddress =>
      'Endpoint address (fill in if required by the connector)';

  @override
  String get llmAccountUiEnterAzure =>
      'Enter Azure OpenAI resource or Azure AI Foundry host; deployment and version are configured separately.';

  @override
  String get llmAccountUiFailedTo =>
      'Failed to read the model directory, please check the account authentication and connection settings.';

  @override
  String get llmAccountSaved => 'Account saved';

  @override
  String get llmAccountOptions => 'Name, models and connection settings';

  @override
  String get llmAccountCatalogRefreshed => 'Model catalog refreshed';

  @override
  String get llmAccountSyncFailed =>
      'Account saved, but synchronization failed. Check your settings.';

  @override
  String get llmAccountUiFindThe =>
      'Find the Account ID on the right side of the Cloudflare Dashboard.';

  @override
  String get llmAccountUiFixedHTTPS =>
      'Fixed HTTPS API endpoint using Command Code.';

  @override
  String get llmAccountUiFixedHTTPSChat =>
      'Fixed HTTPS Chat Completions endpoint using Cline.';

  @override
  String get llmAccountUiFixedHTTPSEndpoint =>
      'Fixed HTTPS endpoint using Kilo Code model gateway.';

  @override
  String get llmAccountUiFixedService => 'Fixed service endpoint';

  @override
  String get llmAccountUiFixedValue => 'fixed value';

  @override
  String get llmAccountUiForExample => 'For example Asia/Taipei or UTC';

  @override
  String get llmAccountUiGetThe =>
      'Get the User API Key (crsr_… or grok_…) from cursor.com/dashboard/api. Cursor IDE login will not be read.';

  @override
  String get llmAccountUiGitHubEnterprise =>
      'GitHub Enterprise Cloud or Server must have Copilot enabled and allow device OAuth. Use the HTTPS instance address; the OAuth application client ID can be provided by the administrator, or left blank to use the public client ID.';

  @override
  String get llmAccountUiGitLabUser => 'GitLab User Settings → Applications';

  @override
  String get llmAccountUiGoogleCloud => 'Google Cloud project ID';

  @override
  String get llmAccountUiGoogleService => 'Google service account';

  @override
  String get llmAccountUiGrokBuild =>
      'Grok Build only opens catalogs of verified subscription models.';

  @override
  String get llmAccountUiGroupMembers =>
      'Group members under the same model reference must use the same chat protocol.';

  @override
  String get llmAccountUiHourWindow => '5 hour window';

  @override
  String get llmAccountUiHoursText => '5 hours';

  @override
  String get llmAccountUiIHave =>
      'I have installed and trusted this executable from Devin official channels';

  @override
  String get llmAccountUiImportAPI => 'Import API credentials from Zed';

  @override
  String get llmAccountUiImportThis => 'Import this account';

  @override
  String get llmAccountUiInheritAccount => 'Inherit account default agreement';

  @override
  String get llmAccountUiInsufficientUpstream => 'Insufficient upstream quota';

  @override
  String get llmAccountUiKeepChecking => 'Keep checking';

  @override
  String get llmAccountUiKiloCodeDevice => 'Kilo Code Device OAuth';

  @override
  String get llmAccountUiKiloCodeUses =>
      'Kilo Code uses fixed service endpoints';

  @override
  String get llmAccountUiKimiCodeAccounts =>
      'Kimi Code accounts can only use verified Coding Plan models.';

  @override
  String get llmAccountUiKimiCodeCLI =>
      'Kimi Code CLI only opens the verified Coding Plan model directory.';

  @override
  String get llmAccountUiLLMAccount => 'LLM account and model group';

  @override
  String get llmAccountUiLeastUsed => 'least used';

  @override
  String get llmAccountUiLeaveBlank =>
      'Leave blank to use the official model catalog and API endpoints for this account type.';

  @override
  String get llmAccountUiLeaveBlankTo =>
      'Leave blank to retain current security credentials';

  @override
  String get llmAccountUiLeaveBlankToIndicate =>
      'Leave blank to indicate no restriction; account and model group are configured separately.';

  @override
  String get llmAccountUiLegacyAI => 'Legacy AI Studio relay (discontinued)';

  @override
  String get llmAccountUiLegacyAIStudio =>
      'Legacy AI Studio web session connections have been retired, please use API Key or supported OAuth instead.';

  @override
  String get llmAccountUiLocalModel => 'Local model reference ID';

  @override
  String get llmAccountUiLocalObservationUsage =>
      'Local observation usage is unknown (routing record cannot be read)';

  @override
  String get llmAccountUiLocalReferences =>
      'Local references are used for compatibility with existing session model IDs; account members will only participate in selection within this stable group.';

  @override
  String get llmAccountUiLocalStatistics =>
      'Local statistics for the last 62 days do not represent account balance.';

  @override
  String get llmAccountUiLogBack => 'Log back into the official Devin CLI';

  @override
  String get llmAccountUiMacOSDenied =>
      'If macOS denies a keychain request, that entry is skipped.';

  @override
  String get llmAccountUiMacOSMay =>
      'macOS may ask, item by item, whether to allow Stroom to check for matching keychain entries when generating an importable manifest.';

  @override
  String get llmAccountUiMainWindow => 'Main window balance remaining';

  @override
  String get llmAccountUiModelAPI => 'Model API protocol';

  @override
  String get llmAccountUiModelGroup => 'Model group deletion failed.';

  @override
  String get llmAccountUiModelGroupLocal =>
      'Model group local cumulative usage: unknown';

  @override
  String get llmAccountUiModelGroupLocalCumulative =>
      'Model group local cumulative usage: unknown (routing record cannot be read)';

  @override
  String get llmAccountUiModelGroupName => 'Model group name';

  @override
  String get llmAccountUiModelID =>
      'Model ID and context length come from a fixed catalog; other capabilities remain unknown.';

  @override
  String get llmAccountUiModelTo => 'model to configure';

  @override
  String get llmAccountUiModelsAndCapabilities =>
      'Models and capabilities come from the upstream directory; above for each model, select the API protocols it declares to support.';

  @override
  String get llmAccountUiModelsCome =>
      'Models come from the Kilo Code directory; API Key and Device OAuth use their own saved credentials.';

  @override
  String get llmAccountUiModelsComeFrom =>
      'Models come from Cline\'s Chat Completions catalog; availability is determined by corresponding account and subscription.';

  @override
  String get llmAccountUiMonthWindow => 'month window';

  @override
  String get llmAccountUiMonthlyQuota => 'Monthly quota remaining';

  @override
  String get llmAccountUiMonthlyText => 'monthly';

  @override
  String get llmAccountUiNativeCompatible =>
      'Native compatible endpoint, no credentials';

  @override
  String get llmAccountUiNoAPI =>
      'No API key is required; the optional key is used for identification only.';

  @override
  String get llmAccountUiNoCertification => 'No authentication';

  @override
  String get llmAccountUiNoLocal => 'No local records (last 62 days)';

  @override
  String get llmAccountUiNoReadable =>
      'No readable Zed OpenAI, Anthropic, Google, Mistral or xAI credentials found.';

  @override
  String get llmAccountUiOfficialDevin =>
      'Official Devin CLI independent login';

  @override
  String get llmAccountUiOfficialDevinCLI =>
      'Official Devin CLI executable absolute path';

  @override
  String get llmAccountUiOldSession => 'Old session reference required member';

  @override
  String get llmAccountUiOnePer =>
      'One per line: model ID, streaming, vision, tools';

  @override
  String get llmAccountUiOnlyLaunch =>
      'Only launch the official devin CLI. The login configuration is saved in the Stroom application directory independent of this account; the host Devin login or API key will not be read.';

  @override
  String get llmAccountUiOnlySaved =>
      'Only saved in platform secure storage; can be left blank for public clients.';

  @override
  String get llmAccountUiOnlyStored =>
      'Only stored in platform secure storage.';

  @override
  String get llmAccountUiPasteCloud => 'Paste Cloud-IDE-JWT';

  @override
  String get llmAccountUiPasteThe =>
      'Paste the JWT itself or the complete “Cloud-IDE-JWT <token>” request header value. Import tokens are not automatically refreshed; credentials for in-app Trae logins are automatically refreshed when they expire.';

  @override
  String get llmAccountUiPercentageText => 'Percentage';

  @override
  String get llmAccountUiPleaseAdd =>
      'Please add models to your account first, and then create a model group.';

  @override
  String get llmAccountUiPleaseConfirm =>
      'Please confirm that this executable file comes from Devin official installation channel.';

  @override
  String get llmAccountUiPleaseEnter => 'Please enter an account name.';

  @override
  String get llmAccountUiPleaseEnterA =>
      'Please enter a valid HTTPS Qoder OAuth admin endpoint.';

  @override
  String get llmAccountUiPleaseEnterAValid =>
      'Please enter a valid Azure HTTPS resource host, deployment ID, and API version.';

  @override
  String get llmAccountUiPleaseEnterAValidAmazon =>
      'Please enter a valid Amazon Q OAuth credentials JSON and supported region.';

  @override
  String get llmAccountUiPleaseEnterAValidCloudflare =>
      'Please enter a valid Cloudflare Account ID.';

  @override
  String get llmAccountUiPleaseEnterAValidGitHub =>
      'Please enter a valid GitHub Enterprise HTTPS instance address.';

  @override
  String get llmAccountUiPleaseEnterQODER =>
      'Please enter QODER_OAUTH_CLIENT_ID and client secret.';

  @override
  String get llmAccountUiPleaseEnterThe =>
      'Please enter the Cursor User API Key starting with crsr_.';

  @override
  String get llmAccountUiPleaseEnterTheAmazon =>
      'Please enter the Amazon Q credentials JSON containing the AWS Builder ID refresh token.';

  @override
  String get llmAccountUiPleaseEnterYour =>
      'Please enter your GitLab Duo OAuth client ID.';

  @override
  String get llmAccountUiPleaseFill =>
      'Please fill in the full path to the official Devin CLI executable.';

  @override
  String get llmAccountUiPleaseProvide =>
      'Please provide the Google OAuth Desktop client ID and corresponding client secret.';

  @override
  String get llmAccountUiPleaseRefresh =>
      'Please refresh the model directory first and select the protocol in its supportedApiProtocols.';

  @override
  String get llmAccountUiPleaseSelect =>
      'Please select a supported authentication method before saving this account.';

  @override
  String get llmAccountUiPollingText => 'polling';

  @override
  String get llmAccountUiPrioritizeConsumption =>
      'Prioritize consumption of lower balances';

  @override
  String get llmAccountUiPrioritizeHigher => 'Prioritize higher balances';

  @override
  String get llmAccountUiQoderAdministrator =>
      'Qoder administrator configures OAuth';

  @override
  String get llmAccountUiQuotaAnd => 'Quota and Concurrency Strategy';

  @override
  String get llmAccountUiQuotaAndFallback => 'Quota and fallback strategy';

  @override
  String get llmAccountUiQuotaAndUsage =>
      'Quota and usage limit must be non-negative; percentage cannot exceed 100.';

  @override
  String get llmAccountUiQwenCloud => 'Qwen Cloud region ID';

  @override
  String get llmAccountUiReadyText => 'Ready';

  @override
  String get llmAccountUiRefreshModel => 'Refresh model directory';

  @override
  String get llmAccountUiRemoveMember => 'Remove member';

  @override
  String get llmAccountUiRequestCanceled => 'Request canceled';

  @override
  String get llmAccountUiRequestText => 'Request';

  @override
  String get llmAccountUiRetrustCurrent =>
      'Retrust current CLI executable and update SHA-256';

  @override
  String get llmAccountUiRollingWindow => 'rolling window';

  @override
  String get llmAccountUiSOLOUses =>
      'SOLO uses a fixed Trae service endpoint; only send Cloud-IDE-JWT to that endpoint. Pasted tokens will need to be re-entered approximately 14 days later.';

  @override
  String get llmAccountUiSameConnector => 'Same connector account';

  @override
  String get llmAccountUiSamePriority => 'Same priority selection';

  @override
  String get llmAccountUiSavedIn => 'Saved in platform secure storage';

  @override
  String get llmAccountUiServiceAccount => 'Service account JSON';

  @override
  String get llmAccountUiSessionToken => 'session token';

  @override
  String get llmAccountUiStroomDevin =>
      'Stroom Devin CLI login configuration created separately for this account';

  @override
  String get llmAccountUiStroomFixes =>
      'Stroom fixes the SHA-256 of the current file; refuses to start if the file is changed.';

  @override
  String get llmAccountUiSubmitTo =>
      'Submit to platform secure storage only; leave blank to preserve existing OAuth client secret.';

  @override
  String get llmAccountUiSubscribeTo => 'Subscribe to OAuth';

  @override
  String get llmAccountUiSuspendedText => 'Suspended';

  @override
  String get llmAccountUiTestThe => 'Test the local Auggie CLI';

  @override
  String get llmAccountUiTheAbility =>
      'The ability is explicitly declared; use vision=false to explicitly disable it, and leave it unknown if not filled in.';

  @override
  String get llmAccountUiTheAccount =>
      'The account has been deleted, but the cleanup of the old configuration failed.';

  @override
  String get llmAccountUiTheAccountHas =>
      'The account has been suspended and will not participate in routing.';

  @override
  String get llmAccountUiTheAccountNeeds =>
      'The account needs to be re-authenticated before it can participate in routing.';

  @override
  String get llmAccountUiTheAccountOr =>
      'The account or model group cannot be read.';

  @override
  String get llmAccountUiTheAccountWas =>
      'The account was deleted, but the OAuth revocation failed. Please go to the provider account settings to revoke the authorization.';

  @override
  String get llmAccountUiTheCalendar =>
      'The calendar window needs to be filled in with the time zone.';

  @override
  String get llmAccountUiTheConcurrency =>
      'The concurrency upper limit must be a positive integer, or left blank to indicate no limit.';

  @override
  String get llmAccountUiTheConnection =>
      'The connection status is unknown; the route can still try to request, please update the status according to the request result.';

  @override
  String get llmAccountUiTheCorresponding =>
      'The corresponding members and local reference IDs of the old session model references need to be retained.';

  @override
  String get llmAccountUiTheDeployment =>
      'The deployment ID will be used as the account\'s unique upstream model ID.';

  @override
  String get llmAccountUiTheLegacyAI =>
      'The legacy AI Studio web session connection has been retired. Please select an API Key or a supported OAuth and reauthorize.';

  @override
  String get llmAccountUiTheModel =>
      'The model group failed to save. Please confirm that the corresponding upstream model exists in the member account.';

  @override
  String get llmAccountUiTheModelDirectory =>
      'The model directory can be refreshed after saving the account and modifications.';

  @override
  String get llmAccountUiTheModelGroup =>
      'The model group currently has no members.';

  @override
  String get llmAccountUiTheOptional =>
      'The optional AI Horde API Key only increases the queuing priority (kudos) and does not increase model permissions. Select \"No authentication\" to use anonymous mode.';

  @override
  String get llmAccountUiTheRemaining =>
      'The remaining amount of the sub-window';

  @override
  String get llmAccountUiTheRouting => 'The routing policy failed to be saved.';

  @override
  String get llmAccountUiTheSelected =>
      'The selected CLI path is invalid or not executable.';

  @override
  String get llmAccountUiThereAre => 'There are no routable account members';

  @override
  String get llmAccountUiThisAccount =>
      'This account\'s model group will not appear in chat and Task Flow model selectors.';

  @override
  String get llmAccountUiThisStep =>
      'This step will not save the account; you still need to confirm the accounts you want to import one by one later.';

  @override
  String get llmAccountUiTraeThe =>
      'Trae The login is not completed, please try again or use Cloud-IDE-JWT to import manually.';

  @override
  String get llmAccountUiUnableTo =>
      'Unable to read system keychain. Please check your system keychain access permissions and try again.';

  @override
  String get llmAccountUiUncloseAIUses =>
      'UncloseAI uses fixed OpenAI Chat Completions endpoint';

  @override
  String get llmAccountUiUnitText => 'unit';

  @override
  String get llmAccountUiUpstreamConnection => 'Upstream connection failed';

  @override
  String get llmAccountUiUpstreamModels => 'Upstream models and capabilities';

  @override
  String get llmAccountUiUpstreamRejects => 'Upstream rejects request';

  @override
  String get llmAccountUiUpstreamRequest => 'Upstream request failed';

  @override
  String get llmAccountUiUpstreamRequests => 'Upstream requests are limited';

  @override
  String get llmAccountUiUpstreamService => 'Upstream service error';

  @override
  String get llmAccountUiUseThe =>
      'Use the native Codex CLI. Please run codex login in the terminal first; Stroom does not read or save CLI login data.';

  @override
  String get llmAccountUiUseTheNative =>
      'Use the native ZCode app-server and GLM Coding Plan. Please log in in the official ZCode app first if needed; Stroom does not read or save ZCode login data.';

  @override
  String get llmAccountUiUsingThe =>
      'Using the AWS default credential chain for the run environment';

  @override
  String get llmAccountUiVertexAI =>
      'Vertex AI Partners requires a valid Google Cloud project and a service account with permissions; Express API Key only supports Gemini.';

  @override
  String get llmAccountUiVertexAIPartners =>
      'Vertex AI Partners requires a valid project ID; the service account can be read from JSON, and the API Key must be bound to the project.';

  @override
  String get llmAccountUiWeeklyQuota => 'Weekly quota remaining';

  @override
  String get llmAccountUiWeeklyText => 'weekly';

  @override
  String get llmAccountUiWeeklyWindow => 'weekly window';

  @override
  String get llmAccountUiWorkBuddyCLI => 'WorkBuddy CLI Device OAuth';

  @override
  String get llmAccountUsageRemainingLabel => 'Remaining';

  @override
  String get llmAccountUsageTotalLabel => 'Total';

  @override
  String get llmAccountUsageUsedLabel => 'Used';

  @override
  String get llmAccountUseModelGroup => 'Use model group routing';

  @override
  String get llmAccountsTab => 'Accounts';

  @override
  String get llmAddMember => 'Add member';

  @override
  String get llmAddModelGroupMemberTitle => 'Add model-group member';

  @override
  String get llmAzureApiVersionLabel => 'Azure API version';

  @override
  String get llmAzureDeploymentIdLabel => 'Azure deployment ID';

  @override
  String get llmAzureApiVersionHelp =>
      'The default follows the Azure model catalog configuration.';

  @override
  String get llmCancel => 'Cancel';

  @override
  String llmCliReady(Object cli) {
    return '$cli CLI is installed and ready.';
  }

  @override
  String get llmCloudflareAccountIdLabel => 'Cloudflare account ID';

  @override
  String get llmConcurrencyLimitLabel => 'Concurrency limit';

  @override
  String llmConfirmDeleteAccount(String account) {
    return 'Delete “$account” and remove the account from model groups?';
  }

  @override
  String llmConfirmDeleteModelGroup(String group) {
    return 'Delete routing for “$group”? Existing conversation model references will not be changed.';
  }

  @override
  String get llmConnectionStatusLabel => 'Connection status';

  @override
  String get llmDelete => 'Delete';

  @override
  String get llmEdit => 'Edit';

  @override
  String get llmFallbackScopeLabel => 'Cross-account fallback scope';

  @override
  String llmImportStoppedAfterLegacySyncFailure(int count) {
    return 'Imported $count account(s), but syncing the legacy configuration failed.';
  }

  @override
  String llmImportedAccounts(Object count) {
    return 'Safely imported $count provider accounts.';
  }

  @override
  String get llmKeepLegacyGroup => 'Keep model group for older conversations';

  @override
  String llmKeychainImportAccountSource(String account, String provider) {
    return 'Import “$account” from the local keychain into a Stroom $provider API account.';
  }

  @override
  String get llmKeychainImportExistingAccountNotice =>
      'This updates the Stroom account key and keeps its name, models, and routing settings.';

  @override
  String get llmKeychainImportSecurityNote =>
      'After you confirm, Stroom rereads and verifies the credential. The key is never shown in the interface.';

  @override
  String get llmLastAttemptedAccount => 'Last account attempted';

  @override
  String get llmLocalObservedUsageHeading => 'Locally observed usage';

  @override
  String get llmMembersHeading => 'Members';

  @override
  String get llmModelApiProtocolLabel => 'Model API protocol';

  @override
  String get llmModelGroupSettings => 'Model group settings';

  @override
  String get llmModelGroupsTab => 'Model groups';

  @override
  String get llmModelsCapabilitiesHeading => 'Models and capabilities';

  @override
  String llmNoAccountCanProcessModel(String model) {
    return 'No account can handle $model.';
  }

  @override
  String get llmNoModelGroups => 'No model groups yet.';

  @override
  String get llmNoModelsConfigured => 'No models configured';

  @override
  String get llmOpenferenceCatalogNote =>
      'Available models depend on the Openference account plan. An offline catalog does not grant access.';

  @override
  String get llmPriorityTierLabel => 'Priority tier';

  @override
  String llmPriorityTierValue(int tier) {
    return 'Tier $tier';
  }

  @override
  String get llmQwenCloudRegionHelp =>
      'The API key is tied to a region. Supported: ap-southeast-1, cn-beijing, eu-central-1, cn-hongkong, ap-northeast-1, us-east-1.';

  @override
  String get llmRemainingQuotaFloorLabel => 'Minimum remaining quota';

  @override
  String get llmRequestUsedAccount => 'This request used account';

  @override
  String get llmRouteDecisionAccountIdInvalid => 'Invalid account ID';

  @override
  String get llmRouteDecisionAccountMissing => 'Account deleted';

  @override
  String get llmRouteDecisionAccountUnavailable =>
      'Account has been suspended or needs to be re-authenticated';

  @override
  String get llmRouteDecisionBalanceAtOrBelowReserve =>
      'The balance has reached or fallen below the reserve line';

  @override
  String get llmRouteDecisionBalanceUnknownOrIncomparable =>
      'Quota unknown or units of measurement not comparable';

  @override
  String get llmRouteDecisionCapabilityMismatch =>
      'The account model does not support the capabilities required for this request';

  @override
  String get llmRouteDecisionConcurrencyLimit =>
      'The account or model group has reached the concurrency limit';

  @override
  String get llmRouteDecisionConnectionUnknown => 'Connection status unknown';

  @override
  String get llmRouteDecisionConnectorProtocolIncompatible =>
      'The connector protocol does not apply to this chat model';

  @override
  String get llmRouteDecisionConversationIdInvalid =>
      'Invalid conversation ID; session affinity not used';

  @override
  String get llmRouteDecisionCooldown =>
      'The account is still in the fault cooldown period';

  @override
  String get llmRouteDecisionExplicitAccountSelection =>
      'Route according to the account selected by the user';

  @override
  String get llmRouteDecisionFallbackScope =>
      'The fallback range does not allow switching to this connector';

  @override
  String get llmRouteDecisionInvalidWindowTimezone =>
      'Invalid quota window time zone configuration';

  @override
  String get llmRouteDecisionModelGroupAmbiguous =>
      'This model is associated with multiple model groups at the same time';

  @override
  String get llmRouteDecisionModelGroupMissing =>
      'No stable model group found for this model';

  @override
  String get llmRouteDecisionModelMappingMismatch =>
      'The account is not mapped to the selected model';

  @override
  String get llmRouteDecisionModelNotMapped =>
      'The corresponding upstream model cannot be found in the account';

  @override
  String get llmRouteDecisionRequestCancelled => 'Request canceled';

  @override
  String get llmRouteDecisionRequestConnection =>
      'Failed to connect to upstream';

  @override
  String get llmRouteDecisionRequestInvalidRequest =>
      'Upstream rejected the request parameters';

  @override
  String get llmRouteDecisionRequestOther => 'Upstream request failed';

  @override
  String get llmRouteDecisionRequestQuotaExhausted =>
      'Upstream reports that the quota has been exhausted';

  @override
  String get llmRouteDecisionRequestRateLimited => 'Upstream flow control';

  @override
  String get llmRouteDecisionRequestServer => 'Upstream service error';

  @override
  String get llmRouteDecisionReserveBalanceUnknown =>
      'The remaining limit is unknown, so the reserve line cannot be determined';

  @override
  String get llmRouteDecisionReserveFloor =>
      'The remaining quota is below the reserve line';

  @override
  String get llmRouteDecisionReserveFloorReached =>
      'The remaining credit limit is below the reserve line';

  @override
  String get llmRouteDecisionReserveInFlightUsageUnknown =>
      'The usage of requests in progress is unknown, so the reserve line cannot be determined.';

  @override
  String get llmRouteDecisionReserveTotalUnknown =>
      'The total quota amount is unknown, so the reserve line cannot be calculated';

  @override
  String get llmRouteDecisionReserveTotalUnknownOrIncomparable =>
      'Total limit amount is unknown or not comparable';

  @override
  String get llmRouteDecisionReserveUnitUnknownOrIncomparable =>
      'The unit of measurement for the reserve line is unknown or not comparable';

  @override
  String get llmRouteDecisionReserveUsageEstimateUnknown =>
      'The estimated request usage is unknown, so the reserve line cannot be determined.';

  @override
  String get llmRouteDecisionSelectedAccountOutsideGroup =>
      'The selected account does not belong to the current model group';

  @override
  String get llmRouteDecisionSessionAffinity =>
      'Use the most recent successful account from this conversation';

  @override
  String get llmRouteDecisionSessionAffinityPersistenceFailed =>
      'Account continuity could not be saved this time';

  @override
  String get llmRouteDecisionUsageCeiling => 'Usage limit reached';

  @override
  String get llmRouteDecisionUsageCeilingReached => 'Usage limit reached';

  @override
  String get llmRouteDecisionUsageCeilingTotalUnknown =>
      'The total amount used is unknown, so the upper limit cannot be determined';

  @override
  String get llmRouteDecisionUsageEstimateUnknown =>
      'The estimated usage of the request is unknown, and the upper limit cannot be determined';

  @override
  String get llmRouteDecisionUsageInFlightUnknown =>
      'The usage of the request in progress is unknown, and the upper limit cannot be determined';

  @override
  String get llmRouteDecisionUsageSourceMismatch =>
      'The usage amount does not match the data source of the quota';

  @override
  String get llmRouteDecisionUsageUnitMismatch =>
      'Usage measurement units do not match';

  @override
  String get llmRouteDecisionUsageUnknown =>
      'Usage unknown, unable to determine limit';

  @override
  String llmRoutingPolicyTitle(Object target) {
    return 'Routing policy for $target';
  }

  @override
  String get llmSamePrioritySelectionLabel =>
      'Selection among same-priority accounts';

  @override
  String get llmSave => 'Save';

  @override
  String get llmSaveBeforeModelRefresh =>
      'After saving, refresh the model list from your account.';

  @override
  String get llmSavePolicy => 'Save policy';

  @override
  String llmTestLocalCli(Object cli) {
    return 'Test local $cli CLI';
  }

  @override
  String get llmTypeLabel => 'Type';

  @override
  String get llmUpstreamModelLabel => 'Upstream model';

  @override
  String get llmUsageQuotaHeading => 'Usage and quota';

  @override
  String get llmValueLabel => 'Value';

  @override
  String get llmWindowModeLabel => 'Window mode';

  @override
  String get llmWindowUsageCeilingLabel => 'Window usage ceiling';

  @override
  String get llmAccountUiEditAccount => 'Edit account settings';

  @override
  String llmGroupMemberCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count members',
      one: '1 member',
      zero: 'No members',
    );
    return '$_temp0';
  }

  @override
  String get llmAccountUiModelName => 'Model name';

  @override
  String get llmAccountUiRemainingQuota => 'Remaining quota';

  @override
  String get llmAccountUiCatalogSource => 'Catalog source';

  @override
  String get llmAccountUiInheritProtocol => 'Inherit account default';

  @override
  String get llmGroupNeedsAttention => 'A member needs attention';

  @override
  String get llmAccountUiManageCatalog => 'Manage catalog';

  @override
  String get llmAccountUiEditModel => 'Edit model';

  @override
  String get llmAccountUiPause => 'Pause account';

  @override
  String get llmAccountUiResume => 'Resume account';

  @override
  String get llmAccountUiSearchModels => 'Search models';

  @override
  String get llmAccountUiSearchModelsHint => 'Name or upstream ID';

  @override
  String get llmAccountUiCatalogGuidance =>
      'Provider catalog entries can be refreshed; local model settings remain editable.';

  @override
  String get llmAccountUiManualGuidance =>
      'Manual model entries can be managed in the catalog editor.';

  @override
  String get llmAccountUiNoMatchingModels => 'No matching models.';

  @override
  String get llmAccountUiDuplicateAlias =>
      'This account already uses that local model reference in this group.';

  @override
  String get llmAccountCapabilityChat => 'Chat';

  @override
  String get llmAccountCapabilityVision => 'Vision';

  @override
  String get llmAccountCapabilityTools => 'Tools';

  @override
  String get llmAccountCapabilityReasoning => 'Reasoning';

  @override
  String get llmAccountCapabilityAudio => 'Audio';

  @override
  String get llmAccountCapabilityStreaming => 'Streaming';

  @override
  String get llmAccountCapabilityTextOnly => 'Text only';

  @override
  String get llmAccountUiSupportedProtocols => 'Supported protocols';

  @override
  String get llmAccountUiSetupToken => 'Setup token';

  @override
  String get llmAccountUiPersonalAccessToken => 'Personal access token';

  @override
  String get siwcWelcomeTitle => 'You’re using your ChatGPT plan';

  @override
  String get siwcWelcomeMessage =>
      'Eligible AI requests in Stroom use the ChatGPT plan for this account. Manage plan usage and limits in ChatGPT settings.';

  @override
  String get siwcWelcomeDismiss => 'Got it';

  @override
  String get siwcManageUsage => 'Manage usage';

  @override
  String get siwcManageUsageFailed =>
      'Could not open ChatGPT usage settings. Please try again.';

  @override
  String get llmChatGptSignInGuide =>
      'Use your ChatGPT subscription allowance without an API key. Sign in and approve access in the browser. Keep Stroom open so it can save your account automatically.';

  @override
  String get llmChatGptSubscription => 'ChatGPT subscription';

  @override
  String get llmLocalCodexCli => 'Local Codex CLI';

  @override
  String get llmAccountUiLocalCliUnavailable =>
      'Requires a local CLI on desktop; not available on web or mobile.';

  @override
  String llmAccountUiLocalCliAlternative(String alternative) {
    return 'Use $alternative instead';
  }

  @override
  String llmAccountUiLocalCliCurrentAction(String action) {
    return 'Current action: $action';
  }

  @override
  String llmAccountUiLocalCliExpected(String result) {
    return 'Expected: $result';
  }

  @override
  String llmAccountUiLocalCliRecovery(String recovery) {
    return 'If it fails: $recovery';
  }

  @override
  String get llmAccountUiLocalCliStepPrepare => 'Prepare the local CLI';

  @override
  String get llmAccountUiLocalCliStepConnect => 'Connect in Stroom';

  @override
  String get llmAccountUiLocalCliExpectedReady =>
      'The account is saved and Stroom can start the local CLI.';

  @override
  String get llmAccountUiLocalCliRecoverySteps =>
      'Confirm the official CLI is installed and signed in, then retry the check or save the account.';

  @override
  String get llmAccountUiLocalCliStepActionPrepare =>
      'Install and sign in from the official app or terminal.';

  @override
  String get llmAccountUiLocalCliStepActionConnect =>
      'Save the account; run its check button first when available.';

  @override
  String get llmAccountUiLocalCliPrepared =>
      'The local CLI is ready for Stroom to launch on this desktop.';

  @override
  String get llmAccountUiLocalCliAuggiePreparation =>
      'Install Auggie CLI and sign in with `auggie login`; use Test below after saving the account.';

  @override
  String get llmAccountUiLocalCliDevinPreparation =>
      'Install the official Devin CLI, enter its full path below, and confirm that you trust the executable.';

  @override
  String get llmAccountUiLocalCliDevinConnectAction =>
      'New account: save to start its isolated login. Existing account: select Reconnect official Devin CLI, then save.';

  @override
  String get llmAccountUiLocalCliDevinRecovery =>
      'Check the executable path and trust setting below, then save again; for an existing account, enable reconnect first.';

  @override
  String get llmAccountUiQoderPatPreparation =>
      'Create a Qoder Personal Access Token in the official Qoder account settings and copy the token beginning with pt-. Keep it private.';

  @override
  String get llmAccountUiQoderPatPrepared =>
      'You have a private Qoder token that starts with pt-.';

  @override
  String get llmAccountUiQoderPatConnectAction =>
      'Enter the pt- token in the Qoder PAT field below, then save the account.';

  @override
  String get llmAccountUiQoderPatExpectedReady =>
      'The saved token is ready for Qoder requests through the local qodercli.';

  @override
  String get llmAccountUiQoderPatRecovery =>
      'If the token is rejected, create a new pt- token in Qoder and replace the saved token.';

  @override
  String get llmAccountUiQoderPatDetails =>
      'Requests use the local qodercli, support text chat only, and can take up to 45 seconds.';

  @override
  String get llmAccountGuidePrepare => 'Prepare';

  @override
  String get llmAccountGuideConnect => 'Enter and save';

  @override
  String get llmAccountGuideVerify => 'Verify models';

  @override
  String get llmAccountGuideAnonymous =>
      'This mode needs no credential; only confirmed free models are available.';

  @override
  String get llmAccountGuideJson =>
      'Download the matching service-account or cloud credential JSON from your provider’s cloud console.';

  @override
  String get llmAccountGuideFillAndSave =>
      'Fill the required fields above and save. Secrets are kept in platform secure storage. Changing authentication method clears the unsaved credential draft.';

  @override
  String get llmAccountGuideModelRecovery =>
      'Save first, then refresh the model catalog. If discovery fails, check the base URL, protocol, region, key permissions and model access; correct the fields and retry, or enter model IDs manually.';

  @override
  String get llmAccountGuideAzureModelRecovery =>
      'Save first, then check that the Azure host and API version match your resource and that the key can use the deployment. This connector uses the deployment ID as its model. If verification fails, correct the host, deployment ID, API version, or permissions and retry.';

  @override
  String get llmAccountGuideOpenConsole => 'Open official key console';

  @override
  String get llmAccountGuidePaste => 'Paste';

  @override
  String get llmAccountGuideChooseJson => 'Choose JSON file';

  @override
  String get llmAccountGuideInvalidJson =>
      'Credential content is not valid JSON for this authentication method.';

  @override
  String get llmAccountGuideClipboardFailed =>
      'Could not read the clipboard. Copy the credential again and try Paste.';

  @override
  String get llmAccountGuideJsonImportFailed =>
      'Could not read that JSON file. Choose another file or paste the JSON.';

  @override
  String get llmAccountGuideOpenLinkFailed =>
      'Could not open the provider console. Try opening its official address in a browser.';

  @override
  String get llmAccountGoogleClientId => 'Google OAuth Desktop client ID';

  @override
  String get llmAccountGoogleClientSecret => 'Google OAuth client secret';

  @override
  String get llmAccountGitHubEnterpriseClientId =>
      'GitHub Enterprise OAuth client ID (optional)';

  @override
  String get llmAccountGitLabClientId => 'GitLab Duo OAuth client ID';

  @override
  String get llmAccountGitLabClientSecret => 'GitLab Duo OAuth client secret';

  @override
  String get llmAccountGuideCookie =>
      'Only use a trusted API that accepts Cookie directly. Paste the value manually (for example, sid=abc). Stroom won’t open a website or renew the Cookie.';

  @override
  String get llmAccountGuideCookieUrl =>
      'Enter an HTTPS API base URL with its version and no login details, query or fragment.';

  @override
  String get llmAccountGuideCookieInvalid =>
      'Enter a valid Cookie value without the header name or attributes. Enter it again if the server or port changes.';

  @override
  String get llmAccountGuideOmniRoute =>
      'Use a trusted OmniRoute server with Web Cookie already connected. Check billing there. Enter only the gateway key, never cookies.';

  @override
  String get llmAccountGuideLmStudio =>
      'Use the full LM Studio chat URL. On a phone, replace localhost with the address of your computer.';

  @override
  String get llmAccountGuideBaseUrl =>
      'Enter the API base URL, for example https://api.example.com/v1. Do not add a chat/completions path; Stroom adds the selected protocol path.';

  @override
  String get llmAccountGuideAwsChain =>
      'Configure the host AWS profile or instance role with Bedrock invoke permission; Stroom reads the default credential chain.';

  @override
  String get llmAccountGuideOllamaLocal =>
      'For same-device Ollama use http://localhost:11434. On a phone, localhost means the phone; use the reachable host address and allow LAN access.';

  @override
  String get llmAccountGuideCatalogManaged =>
      'Save first and refresh the model catalog when enabled. If refresh is disabled, this connector supplies the models shown and they cannot be edited manually.';

  @override
  String get llmAccountGuideBedrockJson =>
      'Create JSON with AccessKeyId and SecretAccessKey from AWS IAM security credentials; include SessionToken for temporary keys.';

  @override
  String get llmAccountGuideAmazonQJson =>
      'Import AWS Builder ID OAuth JSON containing refresh_token. Do not paste browser cookies or an AWS account password.';

  @override
  String get llmOcrAccountSyncFailed =>
      'OCR account sync failed. Check the settings in account management.';

  @override
  String get llmAccountUiCrossAccount => 'Cross-account rollback range';
}
