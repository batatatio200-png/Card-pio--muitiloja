from pathlib import Path
p=(Path('booking-public.html') if Path('booking-public.html').exists() else Path('scratch/booking-public.html')).read_text()
checks={
 'responsive mobile form':'@media(max-width:600px)' in p,
 'appointment service, date, resource and time selection':all(f'id="{x}"' in p for x in ['service','date','resource','slots']),
 'collects minimum customer contact and consent':all(f'id="{x}"' in p for x in ['name','phone','email','note']) and 'histórico de atendimentos nesta loja' in p,
 'loads shared public catalog and availability':"booking_public_get_catalog" in p and "booking_public_list_slots" in p,
 'submits appointment request with selected slot through gateway':"booking-appointment-request" in p and "p_local_time:selected.local_label+':00'" in p,
 'does not claim request is confirmed':"aguardando confirmação da loja" in p and 'Pedido enviado' in p,
 'shows price and required deposit clearly':'price_cents' in p and 'deposit_cents' in p and "money(s.deposit_cents)" in p,
 'preview uses isolated TEST project only':"booking-preview-config.js" in p,
}
for name,ok in checks.items(): print(('PASS' if ok else 'FAIL'),name)
if not all(checks.values()): raise SystemExit(1)
print('PASS public booking UI contract (static only; browser validation pending)')
