import json
from urllib.error import HTTPError
from urllib.request import Request, urlopen

URL='https://ejsiymcevzdxeefptvmq.supabase.co'
KEY='sb_publishable__tqSzPccUEuhSAvo63h_7w_dMS2-Q0X'
def call(fn, body):
    req=Request(URL+'/rest/v1/rpc/'+fn, data=json.dumps(body).encode(), headers={'apikey':KEY,'Authorization':'Bearer '+KEY,'Content-Type':'application/json'}, method='POST')
    with urlopen(req, timeout=15) as r: return r.status, json.loads(r.read())
def guide(**kw):
    args={'p_place':None,'p_category':None,'p_group_size':None,'p_max_price':None,'p_context':None}
    args.update(kw)
    return call('get_public_partner_guide',args)[1]
base=guide()
assert len(base)==1 and base[0]['title']=='Trilha de teste do Guia'
assert guide(p_place='inexistente')==[]
assert len(guide(p_place='Centro'))==1
assert len(guide(p_category='lazer'))==1 and guide(p_category='hospedagem')==[]
assert len(guide(p_group_size=8))==1 and guide(p_group_size=9)==[]
assert guide(p_max_price=49)==[] and len(guide(p_max_price=50))==1
assert len(guide(p_context='table'))==1 and guide(p_context='lodging')==[]
assert call('get_featured_partner_for_entry',{'p_context':'table'})==(200,[])
# The obsolete predicate is not an anonymous store-status oracle.
try:
    call('is_partner_store_public',{'p_store_id':'32dcb4aa-6198-415c-87d8-9007939330ef'})
    raise AssertionError('obsolete predicate unexpectedly executable by anon')
except HTTPError as e:
    assert e.code in (401,403,404), (e.code,e.read().decode())
# The anonymous client must use the allowlisted RPC and may not read the profile table directly.
req=Request(URL+'/rest/v1/partner_profiles?select=*',headers={'apikey':KEY,'Authorization':'Bearer '+KEY})
try:
    with urlopen(req,timeout=15) as r: raise AssertionError(f'direct table read unexpectedly allowed: {r.status}')
except HTTPError as e:
    assert e.code in (401,403), (e.code,e.read().decode())
print('OK: anon RPC filters (city/category/capacity/budget/context), curated-only empty result, no direct table read.')
