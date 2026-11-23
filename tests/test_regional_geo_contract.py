from pathlib import Path
from html.parser import HTMLParser
import re

root=Path(__file__).resolve().parents[1]
sql=(root/'supabase/migrations/064_regional_geographic_scope.sql').read_text().lower()
owner=(root/'regional-master-admin.html').read_text().lower()
regional=(root/'regional-master.html').read_text().lower()
assert "boundary_type in ('circle','polygon')" in sql
assert 'regional_point_inside_boundary' in sql
assert 'drop function if exists public.regional_master_create_store(uuid,text,text,text)' in sql
assert 'p_latitude double precision,p_longitude double precision' in sql
assert 'guard_regional_store_location' in sql
assert 'defina primeiro a região autorizada' in sql
assert 'owner_set_regional_region' in owner
assert 'polygon_lat_lon' in owner and 'radius_meters' in owner
assert 'leaflet' in owner and 'draw' in owner
assert 'p_latitude:number($(\'lat\').value)' in regional or 'p_latitude:number($(\'lat\').value)' in regional
assert 'regional_master_create_store' in regional
assert 'não dá acesso ao painel mestre completo' in regional
assert "no post" not in sql
class P(HTMLParser): pass
P().feed(owner);P().feed(regional)
print('PASS: regional geofence source contract and HTML parse')
