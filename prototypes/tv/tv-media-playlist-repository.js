/*
 * Isolated authenticated data adapter for the customer_tv_* schema.
 * This file is deliberately NOT imported by the live admin/player. It uses only
 * the signed-in Supabase client's anon key + session, never a service-role key.
 * RLS and database guards remain authoritative; client-side checks are UX only.
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.TvMediaPlaylistRepository = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  const BUCKET = 'customer-tv-media';
  const MAX_BYTES = 50 * 1024 * 1024;
  const MIME = new Set(['image/png', 'image/jpeg', 'image/webp', 'video/mp4', 'video/webm']);
  const fail = (message) => { throw new Error(message); };
  const safeName = (name) => String(name || 'upload').normalize('NFKD')
    .replace(/[\u0300-\u036f]/g, '').replace(/[^a-zA-Z0-9._-]/g, '_').slice(-100) || 'upload';

  function validateUpload(file) {
    if (!file || !MIME.has(file.type)) fail('Formato não permitido. Use PNG, JPEG, WebP, MP4 ou WebM.');
    if (!Number.isFinite(file.size) || file.size < 1 || file.size > MAX_BYTES) fail('Arquivo vazio ou maior que 50 MB.');
    return file.type.startsWith('video/') ? 'video' : 'image';
  }
  function validateSeconds(n) {
    const value = Number(n);
    if (!Number.isInteger(value) || value < 5 || value > 300) fail('A duração deve ficar entre 5 e 300 segundos.');
    return value;
  }
  function validatePlaylistItems(items) {
    if (!Array.isArray(items) || items.length === 0) fail('A playlist precisa ter pelo menos uma mídia.');
    const seen = new Set();
    return items.map((item, index) => {
      if (!item || typeof item.media_asset_id !== 'string' || !item.media_asset_id) fail('Mídia inválida.');
      if (seen.has(item.media_asset_id)) fail('A mesma mídia não pode aparecer duas vezes nesta sequência.');
      seen.add(item.media_asset_id);
      return { ...item, item_type: 'custom', sort_order: index, display_seconds: validateSeconds(item.display_seconds) };
    });
  }
  function isOnline(lastHeartbeat, now = Date.now(), ttlMs = 90_000) {
    const time = Date.parse(lastHeartbeat);
    return Number.isFinite(time) && now >= time && now - time <= ttlMs;
  }

  function createRepository({ supabase, accountId }) {
    if (!supabase || !accountId) fail('Informe o cliente Supabase autenticado e a central.');
    let verifiedUserId;
    async function owner() {
      const { data: { user }, error } = await supabase.auth.getUser();
      if (error) throw error;
      if (!user) fail('Faça login para gerenciar as mídias da TV.');
      if (!verifiedUserId) {
        const { data, error: e } = await supabase.from('customer_accounts')
          .select('id,primary_user_id').eq('id', accountId).maybeSingle();
        if (e) throw e;
        if (!data || data.primary_user_id !== user.id) fail('A central não pertence ao usuário autenticado.');
        verifiedUserId = user.id;
      } else if (verifiedUserId !== user.id) fail('A sessão mudou; recarregue a central.');
      return user;
    }
    async function licensed() {
      await owner();
      const { data, error } = await supabase.from('customer_feature_license_assignments')
        .select('license_id,customer_feature_licenses!inner(status)')
        .eq('account_id', accountId).eq('feature_key', 'tv_screen');
      if (error) throw error;
      if (!(data || []).some(x => x.customer_feature_licenses && x.customer_feature_licenses.status === 'active'))
        fail('É necessária uma licença de TV ativa nesta central.');
    }
    const result = async (promise) => { const { data, error } = await promise; if (error) throw error; return data; };

    return Object.freeze({
      async listMedia() {
        await licensed();
        return result(supabase.from('customer_tv_media_assets').select('id,media_kind,title,description,media_url,preview_url,is_active,created_at,updated_at').eq('account_id', accountId).order('created_at', { ascending: false }));
      },
      async uploadMedia(file, { title, description = '' } = {}) {
        await licensed();
        const kind = validateUpload(file);
        const name = `${accountId}/${crypto.randomUUID()}-${safeName(file.name)}`;
        const { error: uploadError } = await supabase.storage.from(BUCKET).upload(name, file, { contentType: file.type, upsert: false });
        if (uploadError) throw uploadError;
        const { data: urlData } = supabase.storage.from(BUCKET).getPublicUrl(name);
        const { data, error } = await supabase.from('customer_tv_media_assets').insert({
          account_id: accountId, store_id: null, media_kind: kind,
          title: String(title || file.name).trim().slice(0, 150),
          description: String(description).slice(0, 500), media_url: urlData.publicUrl
        }).select('id,media_kind,title,description,media_url,is_active').single();
        if (error) {
          // Best-effort cleanup; no service role. RLS decides if deletion is allowed.
          await supabase.storage.from(BUCKET).remove([name]);
          throw error;
        }
        return data;
      },
      async updateMedia(id, patch) {
        await licensed();
        const allowed = {};
        if ('title' in patch) allowed.title = String(patch.title).trim().slice(0, 150);
        if ('description' in patch) allowed.description = String(patch.description).slice(0, 500);
        if ('is_active' in patch) allowed.is_active = Boolean(patch.is_active);
        if (!Object.keys(allowed).length) fail('Nenhuma alteração permitida.');
        return result(supabase.from('customer_tv_media_assets').update(allowed).eq('id', id).eq('account_id', accountId).select('id,media_kind,title,description,media_url,is_active').single());
      },
      async createPlaylist(name) {
        await licensed();
        const clean = String(name || '').trim();
        if (!clean || clean.length > 100) fail('O nome da playlist deve ter de 1 a 100 caracteres.');
        return result(supabase.from('customer_tv_playlists').insert({ account_id: accountId, store_id: null, playlist_name: clean }).select('id,playlist_name,is_active').single());
      },
      async addPlaylistItem(playlistId, mediaId, seconds, sortOrder = 0) {
        await licensed();
        return result(supabase.from('customer_tv_playlist_items').insert({ playlist_id: playlistId, item_type: 'custom', media_asset_id: mediaId, display_seconds: validateSeconds(seconds), sort_order: Math.max(0, Number(sortOrder) || 0) }).select('id,playlist_id,media_asset_id,display_seconds,sort_order').single());
      },
      async savePlaylistItems(playlistId, orderedItems) {
        await licensed();
        if (!Array.isArray(orderedItems) || orderedItems.length < 1 || orderedItems.length > 100) fail('A playlist precisa ter de 1 a 100 mídias.');
        const items = orderedItems.map((item) => {
          if (!item || typeof item.media_asset_id !== 'string' || !item.media_asset_id) fail('Mídia inválida.');
          return { media_asset_id: item.media_asset_id, display_seconds: validateSeconds(item.display_seconds) };
        });
        return result(supabase.rpc('save_customer_tv_playlist_items', {
          p_account_id: accountId, p_playlist_id: playlistId, p_items: items
        }));
      },
      async reorderPlaylist(playlistId, orderedItems) {
        await licensed();
        if (!Array.isArray(orderedItems) || orderedItems.some(item => !item || typeof item.id !== 'string' || !item.id)) fail('Cada item precisa ter um identificador para reordenar.');
        const rows = validatePlaylistItems(orderedItems)
          .map((row, i) => ({ ...row, id: orderedItems[i].id }));
        // Sequential partial updates are intentional: schema has no atomic reorder RPC.
        // UI must refresh after an error; never implies transaction/atomicity.
        const updated = [];
        for (const row of rows) {
          updated.push(await result(supabase.from('customer_tv_playlist_items')
            .update({ sort_order: row.sort_order, display_seconds: row.display_seconds })
            .eq('id', row.id).eq('playlist_id', playlistId)
            .select('id,sort_order,display_seconds').single()));
        }
        return updated;
      },
      async assignPlaylist(playlistId, screenId, sortOrder = 0) {
        await licensed();
        return result(supabase.from('customer_tv_screen_playlists').upsert({ screen_id: screenId, playlist_id: playlistId, sort_order: Math.max(0, Number(sortOrder) || 0), is_active: true }, { onConflict: 'screen_id,playlist_id' }).select('screen_id,playlist_id,sort_order,is_active').single());
      },
      async listScreens() {
        await licensed();
        return result(supabase.from('customer_tv_screens').select('id,screen_name,screen_slug,orientation,is_active,license_id').not('license_id', 'is', null).order('screen_name'));
      },
      async listPlaylists() {
        await licensed();
        return result(supabase.from('customer_tv_playlists').select('id,playlist_name,is_active,created_at').eq('account_id', accountId).order('created_at', { ascending: false }));
      }
    });
  }
  return Object.freeze({ BUCKET, MAX_BYTES, validateUpload, validateSeconds, validatePlaylistItems, isOnline, createRepository });
});
