import 'package:moe_core/moe_core.dart';
import 'package:test/test.dart';

/// Shaped like real ZZMI mods: keys set a variable and run a command list
/// that works out `$draw_*` flags; parts draw pieces of one index buffer.
const _mod = r'''
namespace = test

[Constants]
global $active = 0
global $active_skin = 0
global persist $shoes = 1
global persist $hair = 0
global persist $robot = 0
global persist $eyes = 0
global persist $blush = 0
global $draw_Shoes = 0

[Present]
if $active == 1
    run = CommandListUpdate
endif
post $active = 0

[KeyShoes]
condition = $active == 1
key = 1
type = cycle
$shoes = 1,0
run = CommandListUpdate

[KeyHair]
key = h
type = cycle
$hair = 0,1

[KeyEyes]
key = e
type = cycle
$eyes = 0,1

[KeyRobot]
key = r
type = cycle
$robot = 0,1

[KeyBlush]
key = b
type = toggle
$blush = 1

[KeyUiOnly]
key = u
type = cycle
$ui = 0,1

[CommandListUpdate]
$draw_Shoes = 0
if $robot == 0
    $eyes = 0
    if $shoes == 1
        $draw_Shoes = 1
    endif
endif

[TextureOverrideOtherSkinDetect]
hash = 11111111
$active_skin = 2

[TextureOverrideBodyBlend]
hash = 22222222
handling = skip
if DRAW_TYPE == 1
    draw = 100, 0
endif
$active = 1

[TextureOverrideBody]
hash = 33333333
match_first_index = 0
handling = skip
ib = ResourceBodyIB
run = CommandListDrawBody

[CommandListDrawBody]
if $hair == 0
    Resource\ZZMI\Diffuse = ref ResourceHairDiffuse
elif $hair == 1
    Resource\ZZMI\Diffuse = ref ResourceHairDiffuse1
endif
run = CommandList\ZZMI\SetTextures
drawindexed = 900, 0, 0
if $draw_Shoes == 1
    drawindexed = 120, 900, 0
endif
if $robot == 1
    if $eyes == 0
        drawindexed = 30, 1020, 0
    else
        drawindexed = 30, 1050, 0
    endif
endif

[TextureOverrideFace]
hash = 44444444
condition = $active == 1 && $active_skin == 0 && $blush == 1
ps-t0 = ResourceFaceBlush

[ResourceBodyIB]
type = Buffer
format = DXGI_FORMAT_R32_UINT
filename = Body.ib

[ResourceHairDiffuse]
filename = HairDiffuse.dds

[ResourceHairDiffuse1]
filename = HairDiffuse1.dds

[ResourceFaceBlush]
filename = FaceBlush.dds
''';

void main() {
  final walker = VariantWalker(MigotoIni.parse(_mod));

  KeyVariant look(String section, [int index = 1]) => walker
      .variants()
      .singleWhere((v) => v.binding.section == section && v.index == index);

  test('keeps if/else/endif lines in sections', () {
    final s = MigotoIni.parse(_mod).sections
        .firstWhere((s) => s.name == 'CommandListUpdate');
    expect(s.lines.map((l) => l.text), contains('endif'));
    expect(s.lines.first.text, r'$draw_Shoes = 0');
  });

  test('defaults come from Constants', () {
    expect(walker.defaults[r'$shoes'], 1);
    expect(walker.defaults[r'$draw_shoes'], 0);
  });

  test('default frame: flag set, present ran, detector kept to itself', () {
    final f = walker.frame(const {});
    expect(f.draws.map((d) => d.toString()), [
      'TextureOverrideBody drawindexed(900,0,0)',
      'TextureOverrideBody drawindexed(120,900,0)',
    ]);
    expect(f.hasUnknown, isTrue); // DRAW_TYPE
    final body = f.draws.first;
    expect(body.binds['ib'], 'ResourceBodyIB');
    expect(body.binds[r'resource\zzmi\diffuse'], 'ResourceHairDiffuse');
    expect(body.matchFirstIndex, '0');
  });

  test('shoes off hides only the shoes draw', () {
    final v = look('KeyShoes');
    expect(v.sets, {r'$shoes': 0});
    expect(v.context, isEmpty);
    expect(v.changes, hasLength(1));
    expect(v.changes.single.kind, DrawChangeKind.hidden);
    expect(v.changes.single.draw.args, '120,900,0');
  });

  test('a texture swap shows as changed binds on the same draws', () {
    final v = look('KeyHair');
    expect(v.changes.map((c) => c.kind).toSet(), {DrawChangeKind.changed});
    expect(v.changes.first.slots, {r'resource\zzmi\diffuse'});
    expect(
      v.changes.first.after!.binds[r'resource\zzmi\diffuse'],
      'ResourceHairDiffuse1',
    );
  });

  test('a key that needs another key gets it as context', () {
    final v = look('KeyEyes');
    expect(v.context, {r'$robot': 1});
    expect(v.changes.map((c) => '${c.kind.name} ${c.draw.args}'), [
      'hidden 30,1020,0',
      'shown 30,1050,0',
    ]);
  });

  test('an override without a draw counts as the original draw', () {
    final v = look('KeyBlush', 0);
    expect(v.sets, {r'$blush': 1});
    expect(v.changes.single.kind, DrawChangeKind.shown);
    expect(v.changes.single.draw.command, 'original');
    expect(v.changes.single.draw.binds['ps-t0'], 'ResourceFaceBlush');
  });

  test('the default value is not a look; a key with no effect is empty', () {
    expect(
      walker.variants().where((v) => v.binding.section == 'KeyShoes'),
      hasLength(1),
    );
    expect(look('KeyUiOnly').changes, isEmpty);
  });

  test('expressions: precedence, elif, unknown words', () {
    final w = VariantWalker(
      MigotoIni.parse(r'''
[Constants]
global $a = 2
global $b = 0
[TextureOverrideX]
hash = aa
handling = skip
if $a == 1 || $a == 2 && !$b
    drawindexed = 1, 0, 0
endif
if ($a + 1) * 2 == 6
    drawindexed = 2, 0, 0
endif
if $a == 5
    drawindexed = 3, 0, 0
elif $a >= 2
    drawindexed = 4, 0, 0
else
    drawindexed = 5, 0, 0
endif
if time > 0
    drawindexed = 6, 0, 0
else
    drawindexed = 7, 0, 0
endif
if $missing == 0
    drawindexed = 8, 0, 0
endif
'''),
    );
    final f = w.frame(const {});
    expect(f.draws.map((d) => d.args), ['1,0,0', '2,0,0', '4,0,0']);
    expect(f.hasUnknown, isTrue);
  });
}
