import unittest
from pathlib import Path


ADMIN = Path(__file__).parents[1] / "admin.html"
LAYOUT = Path(__file__).parents[1] / "layout.html"


class AdminGuardRegressionTests(unittest.TestCase):
    def test_hidden_attribute_wins_over_inline_flex(self):
        source = ADMIN.read_text(encoding="utf-8")
        self.assertIn("button,.link{", source)
        self.assertIn("[hidden]{display:none!important}", source)

    def test_delegation_handler_checks_master_role_and_fixed_store_ids(self):
        source = ADMIN.read_text(encoding="utf-8")
        self.assertIn("$('delegate').onclick=()=>{if(role!=='master')", source)
        self.assertIn("if(!['enseada','itabg'].includes(store))return", source)

    def test_composition_lab_is_separately_linked_from_admin(self):
        source = ADMIN.read_text(encoding="utf-8")
        self.assertIn("href=\"./layout.html\"", source)

    def test_layout_lab_has_pointer_and_accessible_keyboard_move_resize(self):
        source = LAYOUT.read_text(encoding="utf-8")
        self.assertIn("function bindDrag", source)
        self.assertIn("function bindResize", source)
        self.assertIn("function bindKeys", source)
        self.assertIn("Shift+ArrowRight", source)
        self.assertNotIn("return;e.preventDefault();const r=$('canvas')", source)
        self.assertIn("add('catalog',c.id)", source)
        self.assertIn("categories:[{id:", source)

    def test_store_save_and_reset_are_scoped(self):
        source = ADMIN.read_text(encoding="utf-8")
        self.assertIn("if(role==='master'){localStorage.setItem(GENERAL", source)
        self.assertIn("else{catalog=[];localStorage.removeItem(CAT+store)", source)


if __name__ == "__main__":
    unittest.main(verbosity=2)
