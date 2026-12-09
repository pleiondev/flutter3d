/// The core reads its substances from the catalogue: its generated header
/// is current, and the Dart presets are the catalogue's entries.
///
///     dart test test/materials_header_test.dart
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_matter/flutter3d_matter.dart';
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:test/test.dart';

import '../tool/gen_materials.dart';

/// [value] as the core's f32 holds it.
double _f32(double value) => (Float32List(1)..[0] = value)[0];

void main() {
  test('the generated header is what the catalogue writes', () {
    // Mutation: change a number in materials.dart without running
    // `dart run tool/gen_materials.dart` and this fails.
    final onDisk = File(headerPath).readAsStringSync().replaceAll('\r\n', '\n');
    expect(onDisk, generateMaterialsHeader());
  });

  test("the liquids' presets are the catalogue's entries", () {
    void same(NativeLiquidProperties preset, PhysicalMaterial material) {
      expect(preset.density, material.density, reason: material.id);
      expect(
        preset.viscosity,
        material.fluid!.viscosity!.value,
        reason: material.id,
      );
      expect(
        preset.tension,
        material.fluid!.surfaceTension!.value,
        reason: material.id,
      );
    }

    same(NativeLiquidProperties.water, Materials.water);
    same(NativeLiquidProperties.seawater, Materials.seawater);
    same(NativeLiquidProperties.oliveOil, Materials.oliveOil);
    same(NativeLiquidProperties.honey, Materials.honey);
    same(NativeLiquidProperties.moltenBasalt, Materials.basaltMelt);
    // Decision 3: water at 20 °C, the same on both sides.
    expect(NativeLiquidProperties.water.density, 998.2);
    final heat = NativeLiquidHeat.water(temperature: standardAirTemperature);
    expect(heat.specificHeat, 4182.0);
    expect(heat.conductivity, Materials.water.thermal!.conductivity!.value);
    expect(heat.expansion, Materials.water.thermal!.volumetricExpansion!.value);
    expect(heat.boils, isTrue);
  });

  test("the core's heat presets are the catalogue's entries", () {
    void same(NativeMaterial preset, PhysicalMaterial material) {
      final heat = material.thermal!;
      expect(
        preset.specificHeat,
        _f32(heat.specificHeat!.value),
        reason: material.id,
      );
      expect(
        preset.conductivity,
        _f32(heat.conductivity!.value),
        reason: material.id,
      );
      if (heat.emissivity?.value case final e?) {
        expect(preset.emissivity, _f32(e), reason: material.id);
      }
      // Where the fire model holds a patch alight and what a kilogram gives
      // it: the glow temperature and the effective heat where the entry
      // has them.
      if ((heat.glowTemperature ?? heat.ignitionTemperature)?.value
          case final t?) {
        expect(preset.ignitionTemperature, _f32(t), reason: material.id);
      }
      if ((heat.effectiveHeatOfCombustion ?? heat.heatOfCombustion)?.value
          case final h?) {
        expect(preset.heatOfCombustion, _f32(h), reason: material.id);
      }
      if (heat.radiantFraction?.value case final r?) {
        expect(preset.flameRadiant, _f32(r), reason: material.id);
      }
      if (material.mechanical?.youngsModulus?.value case final e?) {
        expect(preset.modulus, _f32(e), reason: material.id);
      }
      // And the view of the entry is the preset, to the bit.
      final view = NativeMaterial.of(material);
      expect(view.specificHeat, preset.specificHeat, reason: material.id);
      expect(view.flameSpread, preset.flameSpread, reason: material.id);
    }

    same(NativeMaterial.wood(), Materials.wood);
    same(NativeMaterial.oak(), Materials.oak);
    same(NativeMaterial.pine(), Materials.pine);
    same(NativeMaterial.paper(), Materials.paper);
    same(NativeMaterial.paperStack(), Materials.paperStack);
    same(NativeMaterial.cardboard(), Materials.cardboard);
    same(NativeMaterial.thatch(), Materials.thatch);
    same(NativeMaterial.charcoal(), Materials.charcoal);
    same(NativeMaterial.paraffin(), Materials.paraffin);
    same(NativeMaterial.rubber(), Materials.rubber);
    same(NativeMaterial.steel(), Materials.steel);
    same(NativeMaterial.stone(), Materials.granite);
    // The wood fire's flame is the mean gas every wood preset shares.
    expect(
      NativeMaterial.wood().flameTemperature,
      NativeMaterial.oak().flameTemperature,
    );
  });

  test('the fire model reads the glow, the effective heat and the stack', () {
    // Mutation: the charcoal preset reading its ignition temperature, the
    // rubber one its gross heat, or the stack conducting as a sheet.
    final charcoal = Materials.charcoal.thermal!;
    expect(charcoal.ignitionTemperature!.value, 610.15);
    expect(charcoal.glowTemperature!.value, 860.8);
    expect(charcoal.glowTemperature!.confidence, Confidence.estimate);
    expect(NativeMaterial.charcoal().ignitionTemperature, _f32(860.8));
    final rubber = Materials.rubber.thermal!;
    expect(
      rubber.effectiveHeatOfCombustion!.value,
      lessThan(rubber.heatOfCombustion!.value),
    );
    expect(NativeMaterial.rubber().heatOfCombustion, _f32(27e6));
    expect(Materials.paper.thermal!.conductivity!.value, 0.18);
    expect(Materials.paperStack.thermal!.conductivity!.value, 0.05);
    expect(NativeMaterial.paper().conductivity, _f32(0.18));
    expect(NativeMaterial.paperStack().conductivity, _f32(0.05));
    // A plugin's material with both numbers is read the same way.
    const coke = PhysicalMaterial(
      id: 'forge.coke',
      name: 'coke',
      phase: MaterialPhase.solid,
      thermal: ThermalProperties(
        specificHeat: ConstantLaw(800.0),
        conductivity: ConstantLaw(0.2),
        ignitionTemperature: ConstantLaw(700.0),
        glowTemperature: ConstantLaw(900.0),
        heatOfCombustion: ConstantLaw(3.0e7),
        effectiveHeatOfCombustion: ConstantLaw(2.5e7),
        source: 'a test',
      ),
    );
    expect(NativeMaterial.of(coke).ignitionTemperature, _f32(900.0));
    expect(NativeMaterial.of(coke).heatOfCombustion, _f32(2.5e7));
  });

  test("a plugin's material reaches the core through its view", () {
    const peat = PhysicalMaterial(
      id: 'bog.peat',
      name: 'peat',
      phase: MaterialPhase.solid,
      thermal: ThermalProperties(
        specificHeat: ConstantLaw(1900.0),
        conductivity: ConstantLaw(0.06),
        ignitionTemperature: ConstantLaw(500.0),
        heatOfCombustion: ConstantLaw(1.4e7),
        source: 'a test',
      ),
    );
    final view = NativeMaterial.of(peat);
    expect(view.specificHeat, _f32(1900.0));
    expect(view.ignitionTemperature, _f32(500.0));
    // What it does not say is the inert preset's.
    expect(view.emissivity, NativeMaterial.inert().emissivity);
    expect(() => NativeLiquidProperties.of(peat), throwsArgumentError);
  });

  test('a law in temperature is its value at the reference state in the '
      'header, and nothing more', () {
    final header = generateMaterialsHeader();
    // Mutation: write a table of a law's points again, or a law's value at
    // another state, and the header says more than the core reads.
    final viscosity = Materials.water.fluid!.viscosity!;
    expect(viscosity, isA<TableLaw>());
    expect(
      header,
      contains('#define F3D_MAT_WATER_VISCOSITY F3D_R(${viscosity.value})\n'),
    );
    expect(Materials.mercury.fluid!.viscosity, isA<FormulaLaw>());
    expect(header, isNot(contains('_TABLE')));
    expect(header, contains('#define F3D_DEFAULT_FRICTION F3D_R(0.6)'));
    expect(
      header,
      contains(
        '#define F3D_PRESET_DEFAULT_EMISSIVITY '
        'F3D_R(${MaterialCatalog.defaultEmissivity})',
      ),
    );
  });

  test("the Dart views' defaults are the header's", () {
    // Mutation: write 0.9 or 0.6 back into NativeMaterial or DebrisSettings
    // and change MaterialCatalog's, and these part.
    const bare = NativeMaterial(specificHeat: 1000);
    expect(bare.emissivity, MaterialCatalog.defaultEmissivity);
    expect(bare.conductivity, MaterialCatalog.defaultConductivity);
    expect(
      NativeMaterial.inert().emissivity,
      _f32(MaterialCatalog.defaultEmissivity),
    );
    expect(
      DebrisSettings(gravity: standardGravityVector).friction,
      MaterialCatalog.defaultFriction,
    );
    final header = generateMaterialsHeader();
    expect(
      header,
      contains(
        '#define F3D_DEFAULT_FRICTION '
        'F3D_R(${MaterialCatalog.defaultFriction})',
      ),
    );
    // The core's new body takes it from there, not from a number of its
    // own.
    final world = File('csrc/src/f3d_world.c').readAsStringSync();
    expect(world, contains('s->friction = F3D_DEFAULT_FRICTION;'));
  });

  test('σ is one number on both sides', () {
    expect(
      RegExp(r'#define F3D_STEFAN_BOLTZMANN F3D_R\(([^)]+)\)')
          .firstMatch(File(headerPath).readAsStringSync())!
          .group(1),
      stefanBoltzmann.toString(),
    );
  });

  test('a metal that gives its resistivity and no conductivity conducts '
      'heat by its electrons', () {
    // Mutation: leave the electrical group unread in `NativeMaterial.of`.
    // A plugin's alloy with a measured resistivity and no thermal number
    // conducts heat as an inert stone does, a hundred times too slowly.
    const alloy = PhysicalMaterial(
      id: 'forge.alloy',
      name: 'alloy',
      phase: MaterialPhase.solid,
      thermal: ThermalProperties(
        specificHeat: ConstantLaw(450.0),
        source: 'test',
      ),
      electrical: ElectricalProperties(
        resistivity: ConstantLaw(1.0e-7),
        source: 'test',
      ),
    );
    // The Wiedemann–Franz law at the material's 293.15 K: k = L·T/ρ.
    expect(
      NativeMaterial.of(alloy).conductivity,
      _f32(lorenzNumber * 293.15 / 1.0e-7),
    );
    // At a state, at its temperature.
    expect(
      NativeMaterial.of(
        alloy,
        state: MatterState.at(temperature: 600.0),
      ).conductivity,
      _f32(lorenzNumber * 600.0 / 1.0e-7),
    );
    // A measured conductivity is the material's, whatever its resistivity.
    expect(NativeMaterial.of(Materials.copper).conductivity, isNot(0.0));
    expect(
      NativeMaterial.of(Materials.copper).conductivity,
      _f32(Materials.copper.thermal!.conductivity!.value),
    );
  });
}
