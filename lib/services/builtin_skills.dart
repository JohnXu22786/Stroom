import '../models/local_skill.dart';
import 'intelligent_ui_skill.dart';

const kChemicalStructureSkillId = 'builtin:chemical_structure_drawing';

const _chemicalStructure = LocalSkill(
  id: kChemicalStructureSkillId,
  name: 'Chemical Structure Drawing',
  description:
      'Use for molecular structures, skeletal formulas, rings, stereochemistry or reaction mechanisms with structures (e.g. draw aspirin). Skip for plain formulas and equations (e.g. balance ethanol combustion).',
  body: '',
  defaultAllAssistants: true,
);

const _drawingInstructions = r'''
Use the following Markdown formats in Stroom. Choose the simplest accurate representation. Put labels outside fenced blocks.
Check atom valences and ring closures. Preserve formal charges and specified stereochemistry. Balance atoms and net charge in reactions. Ask for clarification if the intended isomer is ambiguous.

- Molecular structure or skeletal formula (aspirin): use one SMILES per block.
```smiles
CC(=O)Oc1ccccc1C(=O)O
```

- Explicit bonds and layout (ethanol): use ChemFig for control over angles and groups.
```chemfig
\chemfig{H_3C-CH_2-OH}
```

- Annotated structures and reaction mechanisms: use TikZ for custom labels and curved arrows. Example of a polar bond with partial charges:
```tikz
\begin{tikzpicture}
\node (H) at (0,0) {$H^{\delta+}$};
\node (Cl) at (2,0) {$Cl^{\delta-}$};
\draw (H) -- (Cl);
\end{tikzpicture}
```

- Molecular formula (ethanol): no skill needed. Write $\mathrm{C_2H_6O}$ inline.
- Balanced equation (ethanol combustion): no skill needed. Use display math.
$$\mathrm{C_2H_5OH + 3O_2 \rightarrow 2CO_2 + 3H_2O}$$
- Net ionic equation (silver chloride precipitation): no skill needed. Use LaTeX or mhchem.
$$\ce{Ag+ + Cl-} \rightarrow \ce{AgCl}$$

Return the Markdown directly. Avoid HTML, raw SVG and full LaTeX documents.
''';

/// Keep discovery metadata separate from per-request instructions.
abstract final class BuiltinSkills {
  static final _entries = {
    kIntelligentUiSkillId: (
      IntelligentUiSkill.listing,
      IntelligentUiSkill.loadInstructions,
    ),
    kChemicalStructureSkillId: (_chemicalStructure, () => _drawingInstructions),
  };

  static Iterable<LocalSkill> get listings =>
      _entries.values.map((entry) => entry.$1);
  static bool contains(String id) => _entries.containsKey(id);
  static LocalSkill? lookup(String id) => _entries[id]?.$1;
  static String? instructions(String id) => _entries[id]?.$2();
}
