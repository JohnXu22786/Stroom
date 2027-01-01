import 'package:ai_sdk_openui/ai_sdk_openui.dart' show PromptOptions;
import 'package:ai_sdk_openui/intelligent_ui.dart';

import '../models/local_skill.dart';

const String kIntelligentUiSkillId = 'builtin:intelligent_ui';
const String kIntelligentUiSkillName = 'Intelligent UI';
const String kIntelligentUiSkillDescription =
    'Draw diagrams, visualize data, illustrate concepts, and build '
    'interactive experiences and tools directly in the conversation. Combine '
    'text, graphics, and controls to let users explore ideas, experiment with '
    'inputs, and see results in real time. Load this skill when the user '
    'requests visual or interactive content, or when it would help them '
    'understand or accomplish something more effectively than text alone.';

/// Read-only built-in skill. Its full registry-derived instructions are built
/// only when the skill is actually activated for a request.
class IntelligentUiSkill {
  static LocalSkill get listing => const LocalSkill(
        id: kIntelligentUiSkillId,
        name: kIntelligentUiSkillName,
        description: kIntelligentUiSkillDescription,
        body: '',
        defaultAllAssistants: true,
      );

  static String loadInstructions() => _prompt;

  static final String _prompt = _buildPrompt();

  static String _buildPrompt() {
    final library = intelligentUiWithout({
      IuiComponent.math,
      IuiComponent.link,
      IuiComponent.map,
      IuiComponent.mapMarker,
      IuiComponent.youTube,
      IuiComponent.htmlView,
      IuiComponent.searchImage,
      IuiComponent.image,
    });
    // Keep component signatures in sync with the pinned registry, but describe
    // only actions the chat host actually implements.
    final registry = library.systemPrompt(
      const PromptOptions(
        preamble:
            'OpenUI Lang is used only inside fenced openui blocks. Mix blocks with ordinary Markdown outside them.',
        bindings: true,
        toolCalls: false,
        builtinFunctions: true,
      ),
    );
    final actions = registry.indexOf('## Action —');
    final streaming = registry.indexOf('## Hoisting');
    final instructions = registry.replaceRange(actions, streaming, r"""
## Action — Button Behavior
Use @Set($variable, value) and @Reset($variable) for local changes.
Button("Ask", @ToAssistant("Tell me more")) puts visible text into an editable draft.
Include relevant input values in that message. No hidden context or automatic sending.
Use explicit actions, never navigation or clipboard actions.

""").replaceAll(', @OpenUrl', '').replaceAll(', @CopyToClipboard', '');
    return '''# Intelligent UI

Use OpenUI Lang only when an interactive or visual presentation helps. Mix ordinary Markdown with fenced OpenUI blocks. Each block must use exactly this form:

```openui
root = Col(...)
```

The root must be `Col`. Use only components, functions, and actions in the registry below. Keep ordinary prose outside the fenced block. Prefer concise, native controls and layouts. Do not use HTML, WebViews, URLs, maps, external fetches, or visual math. Do not invent component names or callbacks. Keep controls meaningful and avoid submitting data without an explicit user action.

$instructions''';
  }
}
