# Schema

This directory contains the canonical schema definitions for Petroglyph Star Wars game XML data files. The schema drives editor intelligence (completions, hover documentation, and diagnostics) in the LSP server.

## Structure

```
schema/
  .schemas/*.json     JSON Schemas the files below are validated against (see Validation)
  eaw/                Empire at War schema (complete)
    _index.json       Manifest consumed by HttpSchemaProvider; carries baselineHash
    types.yaml        Object type registry (125 types)
    kinds.yaml        Object kinds: what makes a game object a planet, a star base, a squadron
    references.yaml   Reference types: the story's own names (flags, event names, branches) a referenceType gives
    tags/*.yaml       125 tag files - one per KeyMapTable from DatabaseMapExport.xml
    enums/*.yaml      57 enum definition files
    meta/
      metafiles.yaml  Metafile type mappings (file registries, singletons, etc.)
  foc/                Forces of Corruption schema (work in progress - extends eaw)
    _index.json
    types.yaml
  lua/                Lua stub files (---@meta) the server and any LuaCATS-aware analyzer read
    _files.json       The stub files, in load order; a server older than this manifest reads api.d.lua alone
    api.d.lua         GENERATED - the engine's Lua API: 133 registered globals, 17 wrapper classes, 320 members
    stdlib.d.lua      The standard library the engine opens (Lua 5.0 shape: base, string, table, security)
    globals.d.lua     The globals each script host maps in (Object, PlayerObject, Target, Budget, ...)
    pg*.d.lua         One stub per vanilla library (PGBase, PGCommands, PGEvents, ...): what a script gets by
                      requiring it, hand-maintained from the library sources and the documentation site
    entrypoints.json  The functions the game and the libraries call by name, with the plan event handlers
  tools/lua/
    api.measured.d.lua  The engine surface as measured from the game's own bindings - never edited here
    overlay.json        Prose, parameter names, ---@aetref reference tags and enum-typed parameters
    generate.js         Merges the two into lua/api.d.lua and adds ---@alias unions from the enum files
```

The Lua API file is generated: `node tools/lua/generate.js` after editing `overlay.json`. The
measured file is a hand-off from the engine measurement and is replaced whole when re-measured.
The custom tag `---@aetref <ReferenceKind>[:<referenceType>]` after a `---@param` says what the
string names (an XML object of a type, a localisation key, a bone, an enum value).

Releasing works like the server repository: nothing publishes on push. **Prepare Release** opens
the version-bump pull request; after it merges, **Release** validates and publishes the tag.
Servers read the newest release, so changes accumulate on `main` between releases.

## Coverage

| Game | Tags | Enums | Meta | Status |
|---|---|---|---|--|
| Empire at War (`eaw`) | 125 | 57 | 1 | Work in progress |
| Forces of Corruption (`foc`) | - | - | - | Work in progress |

FoC inherits all EaW definitions at runtime. The `foc/` directory will carry only overrides and additions that differ from the base game.

## Validation

Every YAML file here is validated against a JSON Schema in [`.schemas/`](.schemas) by the
`validate-schema` workflow, on push and on every pull request. The schemas are deliberately stricter
than the consuming loader, which is lenient enough that mistakes here are silent - a YAML syntax
error takes out the *entire* game schema, an unknown `type:` makes the loader skip that tag, and a
misspelled key is ignored outright. Install
[redhat.vscode-yaml](https://marketplace.visualstudio.com/items?itemName=redhat.vscode-yaml) to get
the same checks while editing; `.vscode/settings.json` already maps them.

See [CONTRIBUTING.md](CONTRIBUTING.md#validation) for the file-to-schema mapping and what to do when
the C# side gains a new value.

## `_index.json` manifest

Consumed by `HttpSchemaProvider` when loading schema from a remote URL. Contains:

- `types`, `kinds`, `tags`, `enums`, `meta`, `references` - ordered lists of relative paths for each category.
- `baselineHash` - SHA-256 over every listed YAML file in manifest order (Tags -> Types -> Kinds -> Enums -> Meta -> References), each file's bytes as committed: the git blobs, with LF line endings, exactly as a release tag serves them from raw.githubusercontent.com. Used for a single-hash cache-validity check instead of re-reading every file. A consumer that downloads the listed files at a tag and hashes them in that order gets the same value.

`UpdateSchemaHash.ps1` computes `baselineHash` from the staged files and writes it into `_index.json`. Run it after staging a YAML change, or install it as the clone's pre-commit hook. The `validate-schema` workflow runs it with `-Check` on every pull request and before every release, and fails when the committed value is stale. When you add or remove a YAML file you must update the corresponding list in `_index.json` manually before committing. `.gitattributes` keeps every text file LF in every checkout.

## `types.yaml`

One entry per game object type:

| Field | Required | Description |
|---|---|---|
| `typeName` | Yes | Matches the `KeyMapTable.Name` from `DatabaseMapExport.xml` |
| `nameTag` | No | XML attribute that identifies instances (almost always `Name`) |
| `description.en` | No | English prose description |

115 of 124 types have `nameTag: Name`. The 9 singleton types (`GameConstants`, `AudioConstants`, `TacticalCameraConstants`, `RadarMap`, `DifficultyAdjustment`, `Draw3DTextCrawl`, `WeatherAudioManager`, `GraphicDetailSetting`, `GraphicDetailHardwareProfile`) have no `nameTag`.

## Tag files (`tags/*.yaml`)

Each file corresponds to one `KeyMapTable` and lists every XML parameter the engine recognises. The file stem must match the `typeName` exactly.

```yaml
tags:
  - tag: My_Tag
    type: NameReference
    referenceKind: xmlObject        # omit when the value names nothing
    referenceType: SFXEvent         # the target type or kind, for xmlObject and workspaceFile
    enumName: MyEnum                # required when referenceKind is enum
    valueGroup: Locomotor           # with enumName: only the members in this group, or in none
    multipleAllowed: true           # omit unless the tag may repeat on one object
    caseSensitive: true             # omit unless the engine matches the name letter by letter
    notes:                          # optional, see below
      - kind: Since
        value: "1.05"
    description:
      en: "English description."
```

### Tag name case

The engine matches tag names in any letter case. Its tag tables upper-case every tag name when they are built and upper-case the element's name before each lookup, so `<Texture_Name>`, `<texture_name>` and `<TEXTURE_NAME>` are the same tag. Measured in the 2024 x64 build: all 123 tag tables go through that one lookup.

`caseSensitive: true` marks the exceptions: a tag that a parser of its own compares exactly. There is one. The plot manifest's parser compares `Lua_Script` ignoring case, but `Active_Plot` letter by letter, and only an exact `Active_Plot` makes a plot active. Every other element of a plot manifest, `Suspended_Plot` or any other name, loads its file as a suspended plot.

Because the engine does not distinguish the case of a name, the schema spells each name one way, in title case (`Texture_Name`, `Min_Geometry_LOD`), even where the shipped files of a type write it in lower case. A consumer can key tags by name without folding case.

### `notes`

Everything worth saying about a tag beyond its description. Replaces the `deprecated`, `untested` and `availableSince` fields of schema 1.x, which the schema now rejects.

| Kind | Meaning |
|---|---|
| `BuggedInEngine` | Accepted by the parser, but does nothing or the wrong thing; shown as an error |
| `Deprecated` | Worked once; something replaced it |
| `Untested` | Believed correct, never verified against the shipped data |
| `Remark` | A caveat with nothing to act on |
| `Since` | The version the tag appeared in, carried in `value` |

Every kind but `Since` carries its prose in `text.en`.

### `type` values

Every value the `type` field accepts. The parser matches them ignoring case. A type says how the value is shaped; what it names comes from `referenceKind`, `enumName` or `slots`.

**Scalars**

| Type | Description |
|---|---|
| `Boolean` | `Yes` / `No` |
| `Int` | Signed integer |
| `UInt` | Unsigned integer |
| `Float` | Floating-point number, parsed leniently (`1`, `1.0`, `1.0f`) |
| `NormalizedFloat` | Float in [0, 1] |
| `RGBA` | `R G B A` colour, components 0-255 |
| `DynamicEnumValue` | One value of the enum named by `enumName` |
| `EnumValueList` | Comma-separated values of the enum named by `enumName` |
| `ShipClassType` | Ship class enum value |
| `ProjectileCategory` | Projectile category enum value |
| `ProjectileCategoryList` | Comma-separated projectile categories |
| `CableRenderMode` | Cable-attack render mode |
| `CombatModType` | Combat modifier a projectile applies (`Projectile_Combat_Mod`) |
| `PositionLabel` | Named position (`In_Base`, `Out_Base`, `Orbital`) |
| `UvSlotIndex` | UV channel index, 0-3 |

**Vectors and lists**

| Type | Description |
|---|---|
| `FloatVector2` | Two floats |
| `FloatVector3` | Three floats |
| `FloatVector4` | Four floats |
| `FloatVector3List` | Space-separated `FloatVector3` values |
| `IntList` | Space- or comma-separated integers |
| `FloatList` | Space- or comma-separated floats |
| `FloatTupleList` | Comma-separated float pairs; the engine requires at least two |
| `IntFloatTupleList` | Comma-separated `int, float` pairs; the engine requires at least two |

**References**

| Type | Description |
|---|---|
| `NameReference` | One name - an object, a file or a text key; `referenceKind` says which |
| `NameReferenceList` | Space-separated names; `referenceKind` says what they name |
| `TypeReference` | One object, from a pool the engine looks up directly |
| `TypeReferenceList` | Space-separated `TypeReference` values |
| `GameObjectTypeReferenceList` | Space-separated game object names |
| `FactionReference` | One faction name |
| `SFXEventReference` | One SFX event |
| `SpeechEventReference` | One speech event |
| `MusicEventReference` | One music event |
| `SfxEventHudReference` | One SFX event, played as HUD feedback |
| `ShipNameTextFileList` | Ship-name text files |

**Pairs, maps and groups**

| Type | Description |
|---|---|
| `TupleList` | Comma-separated items in repeating groups; `slots` says what each item of a group is |
| `ListMap` | Comma-separated keys, each followed by the items it maps to; `slots` names the key and the item |
| `ConditionalSfxEvent` | Unit type, then the SFX event that replaces the default for it |
| `ConditionalSpeechEvent` | Unit type conditions joined by Or/And, then a speech event |
| `HardPointSfxMap` | `HardPointType, SFXEvent` pairs; the event may be empty |
| `AbilitySfxMap` | `ability, SFXEvent` pairs; the event may be empty |
| `AbilityModMultiplier` | `AbilityMultiplierType, float` pairs |
| `AbilityModFlag` | `AbilityFlagType, bool` pair |
| `UnitSpawnTable` | `UnitType, count` pairs; -1 is the default stack size |
| `UnitSpawnProbabilityTable` | `UnitType, probability` pairs |
| `DeathCloneSpec` | `condition, UnitType` pair |
| `InaccuracyMap` | `category, distance` pairs |
| `CategoryToFloatMap` | `category, float` pairs |
| `CategoryToIntegerMap` | `category, int` pairs |
| `HardPointTypeToTextureMap` | Texture per hardpoint type (the target reticles) |
| `LocalisationToTextureMap` | Texture per language (the localised splash screens) |
| `DamageToArmorMod` | Damage modifier per damage and armor type (`Damage_To_Armor_Mod`) |
| `MusicEventPerFactionMap` | `Faction, MusicEvent` pairs |
| `PerFactionValue` | `Faction, value` pairs |
| `PerFactionPlanet` | `Faction, Planet` pair |
| `PerFactionIntMap` | `Faction, int` pairs |
| `ForceDeploymentList` | `Faction, Planet, UnitType` groups |
| `MovieFrameTrigger` | Frame number, then an event name |
| `CommandBarProperty` | Command bar property name, then its value |

**Child-element containers**

| Type | Description |
|---|---|
| `AbilityDefinitionSubObjectList` | Child elements, each an ability named by its element |
| `GuiActivatedAbilityDefinitionSubObjectList` | `Unit_Ability` child elements |
| `ActionDefinitionSubObjectList` | Action definition child elements (`HeroClashType`) |

**Hardware and audio**

| Type | Description |
|---|---|
| `Double` | Number read as a double, unclamped: hardware figures (CPU MHz, texture memory MB, fill rate) |
| `ShaderVersionHex` | Shader version in hex (`0x0200` = shader model 2.0) |
| `VendorIdHex` | GPU vendor id in hex (`0x10DE`) |
| `HexUIntList` | List of hex numbers (GPU device ids); an item that is not hex reads as 0 |
| `AudioParamInt` | Small audio integer: priority, pitch, pan |
| `SfxPercentage` | Integer percentage 0-100, for volume and probability |
| `SfxCount` | Play count or concurrent instances; -1 is unlimited |
| `Audio3dProviderName` | Quoted 3D audio provider name |
| `WeatherSfxEventLoop` | Weather, a number, and an SFX event, one sound per value; fewer than three items add nothing |
| `WeatherSfxEventIntermittent` | Weather, a number, an SFX event, and two more numbers; fewer than five items add nothing |
| `AmbientSfxEventIntermittent` | A name, an SFX event, and two numbers; fewer than four items add nothing |
| `SfxEventPerWeatherMap` | Weather and an SFX event, one event per weather; a weather name in another letter case stores nothing |

**Unused**

`NormalizedDouble`, `StringList`, `IntVector`, `QuadraticCurve`, `FloatPairList`, `Ignored`, `Type44`, and `AbilityType` are accepted but no shipped tag uses them. The game reads and drops an `Ignored` value, and has no reader for `Type44`.

### `slots`

`TupleList` and `ListMap` say nothing about their items; the tag's `slots` do. Each slot is typed the way a whole tag is - `referenceKind` with `referenceType` or `enumName` - or left untyped, which reads the item as text and checks nothing.

```yaml
  - tag: Land_Terrain_Model_Mapping
    type: TupleList
    slots:
      - label: Environment          # what the reader calls the item
        referenceKind: enum
        enumName: MapEnvironment
      - label: Model
        referenceKind: modelFile
```

- `TupleList`: the slots repeat in order for the whole value - `Temperate, A.ALO, Arctic, B.ALO`
- `ListMap`: exactly two slots, the key and the item. An item is a key when it IS one, wherever it sits - `Empire, A, B, Rebel, C` is two keys with their objects. The schema rejects a `ListMap` without both slots

### `referenceKind` values

What a value names. Allowed on any tag and on any slot; omitted, the value names nothing and is checked only for its shape. The parser matches these ignoring case.

| Value | Meaning |
|---|---|
| `xmlObject` | A named XML object. `referenceType` is the target type (`Faction`, `SFXEvent`) or an object kind from `kinds.yaml` (`Planet`, `Squadron`), which accepts any object of that kind. On a story event or reward parameter it may also be a reference type from `references.yaml` (`StoryFlag`, `StoryEventName`): a story's own name, not an object |
| `enum` | A value of the enum named by `enumName`. On a tag whose value is a list, such as `TypeReferenceList`, each token |
| `localisationKey` | A localisation key (`TEXT_...`) |
| `modelFile` | An `.alo` model file. The game opens the name as written, then its stem as an `.alo` |
| `textureFile` | A `.dds`, `.tga`, or `.png` texture. The game opens the name as written, then its stem as a `.dds` |
| `audioFile` | An audio sample file (`.wav`, `.mp3`) |
| `mapFile` | A tactical map file (`.ted`) |
| `boneName` | A bone of the object's model |
| `workspaceFile` | A file of the mod; `referenceType` names the file type (`StoryPlotManifest`) |
| `unknown` | A name whose target cannot be classified, such as some story event parameters; not checked |
| `none` | The same as omitting the field |

## Enum files (`enums/*.yaml`)

Two kinds of enum exist.

### Schema-fixed enums (C++ enums)

`kind` is omitted or `schemaFixed`. Values are hardcoded in the engine and stable across all installations. The YAML `values` list is authoritative.

```yaml
name: MyEnum
description:
  en: "English description."
values:
  - name: VALUE_ONE
    description:
      en: "What this value means."
    notes:
      en: "Additional usage notes or caveats."
```

The names the engine compiles in and a tag reads as a list are schema-fixed enums too: `BehaviorModule` (the `Behavior` tags and the locomotor names), `AbilityType` (the `Type` of an ability) and `AbilityClass`. A value's optional `groups` lists the value groups it belongs to; a tag with `valueGroup` accepts only the values in that group or in none, as `Primary_Locomotor_Name` accepts only locomotors. Until schema 3.0.0 these three were hardcoded sets, in a `hardcoded/` directory with a reference kind of their own, `hardcodedSet`; both are gone.

### Dynamic XML enums

`kind: dynamicXml`. Values are defined in game XML files under `data/xml/enum/`. The YAML carries **no** `values` block; values are loaded at runtime from `sourceFile`. Mods may extend these enums.

```yaml
name: GameObjectCategoryType
kind: dynamicXml
isBitfield: true          # present only for bitfield enums; values combine with |
sourceFile: data/xml/enum/gameobjectcategorytype.xml
description:
  en: "English description."
```

Two dynamic enums are bitfields where values combine with `|`: `GameObjectCategoryType` and `GameObjectPropertiesType`.

### StoryEventType - enum with typed parameters

`StoryEventType` is a special schema-fixed enum whose values carry positional parameter definitions. These drive story-scripting validation and hover docs.

```yaml
values:
  - name: STORY_ACCUMULATE
    label:
      en: "Credits accumulated"
    description:
      en: "..."
    params:
      - position: 0
        type: Int
        label:
          en: "Credits"
        description:
          en: "Credit threshold."
      - position: 1
        type: DynamicEnumValue
        enumName: StoryFlagCompareMethod
        optional: true
        description:
          en: "Comparison operator. Defaults to GREATER_THAN."
```

Value fields beside `name`: `label.en`, the display name of the type in one to four words, with a capital first and no full stop; `description.en`, the sentence.

Parameter fields: `position` (0-based), `type` (any tag `type` value), `referenceType`, `enumName`, `optional` (default `false`), `label.en` (the slot's name in one to three words), `description.en`.

## Metafile definitions (`meta/metafiles.yaml`)

Maps well-known XML registry files to the object types they contain. Used by the workspace scanner to infer file types without parsing every file.

```yaml
metafiles:
  - path: data/xml/gameobjectfiles.xml
    metaFileType: fileRegistry
    types:
      - GameObjectType
    description:
      en: "..."
```

### `metaFileType` values

| Value | Meaning |
|---|---|
| `fileRegistry` | Lists XML files; every file it registers is of the given type |
| `directContent` | Contains the actual game objects directly (not a file list) |
| `singleton` | A single-instance file (no `Name` attribute) |
| `special` | Custom handling required (e.g. `StoryParser` campaign files) |