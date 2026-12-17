"""Editor data contract tests; isolated copies, no Godot launch required."""
from pathlib import Path
import json, tempfile, unittest
from unittest.mock import patch
import shutil
import build_catalog as b

class BuildTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name)
        self.root = root
        shutil.copytree(b.ROOT/'scene/world/catalog', root/'scene/world/catalog')
        self.m = root/'sources.json'
        self.m.write_bytes(b.MANIFEST.read_bytes())
        self.src = root/'scene/world/catalog/qiming_hub.tscn'
        self.out = root/'resource/rpg/wells'
        swap = patch.multiple(b, ROOT=root,MANIFEST=self.m,OUT=self.out)
        swap.start()
        self.addCleanup(swap.stop)
    def test_determinism_and_media_boundary(self):
        a=b.compile_world()
        self.assertEqual(a,b.compile_world())
        for path,txt in a.items():
            if path.suffix=='.tres':
                self.assertNotIn('type="Texture2D"',txt)
                self.assertNotIn('type="PackedScene"',txt)
        meta=json.loads(a[self.m.with_name('world_catalog.json')])
        self.assertEqual(len(meta['keys']),12)
    def test_dangling_reference(self):
        self.src.write_text(self.src.read_text().replace('entity_ref = "planet/qiming_hub/planet"', 'entity_ref = "planet/missing/missing"'))
        with self.assertRaisesRegex(ValueError,'dangling'): b.compile_world()
    def test_shared_template_distinct_pages_and_notes(self):
        template=self.root/'rock.tres'
        template.write_text('[gd_resource type="Resource" format=3]\n[ext_resource type="Script" path="res://scripts/rpg/well_planet_def.gd" id="D"]\n[resource]\nscript = ExtResource("D")\ndiameter = 531.0\n')
        for src in [self.src,self.src.with_name('red_iron_belt.tscn')]:
            s=src.read_text().replace('[ext_resource ', '[ext_resource type="Resource" path="res://rock.tres" id="Shared"]\n[ext_resource ',1)
            src.write_text(s.replace('template = SubResource("Planet")','template = ExtResource("Shared")'))
        out=b.compile_world()
        for id in ['qiming_hub','red_iron_belt']:
            self.assertIn('diameter = 531.0',out[self.out/(id+'.tres')])
        self.assertNotIn('向港区进近',out[self.out/'red_iron_belt.tres'])
        self.assertIn('planet/qiming_hub/planet',out[self.m.with_name('world_catalog.json')])
        self.assertIn('planet/red_iron_belt/planet',out[self.m.with_name('world_catalog.json')])
    def test_duplicate_id_or_notes_rejected(self):
        text=self.src.read_text()
        node=text[text.index('[node name="Planet"'):text.index('[node name="Star"')]
        self.src.write_text(text+'\n'+node.replace('name="Planet"','name="Copy"'))
        with self.assertRaisesRegex(ValueError,'duplicate'): b.compile_world()
        self.src.write_text(text+'\n'+node.replace('name="Planet"','name="Copy"').replace('entity_id = &"planet"','entity_id = &"new"'))
        with self.assertRaisesRegex(ValueError,'shared mutable'): b.compile_world()

if __name__=='__main__':unittest.main()
