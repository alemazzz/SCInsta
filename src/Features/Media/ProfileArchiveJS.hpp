// Embedded verbatim in ProfileArchive.xm. Keep in sync with tests/archive.test.js.
R"SCI(
(function* archive(name, pk) {
  function* request(path) {
    const reply = yield {request:path};
    if (reply.failure) throw Object.assign(Error(reply.failure),{fatal:reply.fatal});
    return reply;
  }
  const validID = v => typeof v === "string" && /^\d+(?:_\d+)?$/.test(v) ||
    Number.isSafeInteger(v) && v > 0;
  const best = list => Array.isArray(list) && list.filter(x => x?.url)
    .sort((a,b) => b.width*b.height - a.width*a.height)[0]?.url;
  const seen = new Set();
  function* file(path, url, video = false) {
    if (typeof url !== "string" || !url || !path) { yield {error:"Media non disponibile"}; return; }
    if (!seen.has(path)) {
      seen.add(path);
      yield {path, url, video};
    }
  }
  function* media(folder, item, prefix = "") {
    const id = [item?.id, item?.pk, item?.pk_id].find(validID);
    if (!id) { yield {error:"Identificativo mancante"}; return; }
    const children = item.carousel_media || item.edge_sidecar_to_children?.edges?.map(e=>e.node);
    if (children?.length) {
      for (const [i, child] of children.entries())
        yield* media(folder, child, id+"_"+String(i+1).padStart(2,"0")+"_");
      if (item.carousel_media_count > children.length) yield {error:"Carosello incompleto"};
      return;
    }
    const video = best(item.video_versions) || item.video_url;
    const isVideo = !!video || item.media_type === 2 || !!item.is_video;
    const image = best(item.image_versions2?.candidates) || item.display_url;
    yield* file(folder+"/"+prefix+id, item.media_type === 8 ? null : isVideo ? video : image, isVideo);
  }
  const profile = (yield* request("users/"+pk+"/info/")).user;
  if (!validID(pk) || String(profile?.pk_id ?? profile?.pk ?? profile?.id) !== pk || profile.username?.toLowerCase() !== name)
    throw Error("Profilo non verificato. Controlla l’accesso.");
  if (profile.is_private && profile.followed_by_viewer === false && !profile.is_viewer && !profile.is_own_profile)
    yield {info:"Profilo privato • solo contenuti accessibili"};
  yield* file("Profilo/avatar",profile.hd_profile_pic_url_info?.url || best(profile.hd_profile_pic_versions) || profile.profile_pic_url_hd || profile.profile_pic_url);
  function* pages(path, key, handle) {
    const cursors = new Set();
    let cursor = "";
    do {
      const page = yield* request(path+(cursor ? "?max_id="+encodeURIComponent(cursor) : ""));
      if (!Array.isArray(page[key])) throw Error("Formato non riconosciuto");
      for (const item of page[key]) yield* handle(item);
      if (!page.more_available && !page.has_more) break;
      cursor = page.next_max_id;
      if (typeof cursor !== "string" || !cursor || cursors.has(cursor)) throw Error("Paginazione interrotta");
      cursors.add(cursor);
    } while (true);
  }
  function* problem(e, section) {
    if (e.fatal) throw e;
    yield {error:section+" • "+e.message};
  }
  try {
    let collections = 0;
    yield* pages("highlights/"+pk+"/highlights_tray/","tray",function* (h) {
      collections++;
      const id = String(h?.id || "").replace(/^highlight:/,"");
      if (!validID(id)) { yield {error:"Raccolta senza ID"}; return; }
      const title = String(h.title || "Storie").replace(/[^a-zA-Z0-9_-]+/g,"_").slice(0,48);
      const folder = "Evidenze/"+title+"_"+id;
      const cover = h.cover_media;
      yield* file(folder+"/copertina",cover?.cropped_image_version?.url ||
        best(cover?.image_versions2?.candidates) || h.cover_media_cropped_thumbnail?.url);
      try {
        const key = "highlight:"+id;
        const data = yield* request("feed/reels_media/?reel_ids="+encodeURIComponent(key));
        const reel = data.reels?.[key] || data.reels_media?.find(r=>r.id===key);
        if (!reel?.items?.length) throw Error("Storie non disponibili");
        for (const item of reel.items) yield* media(folder,item);
        if (reel.media_count > reel.items.length || h.media_count > reel.items.length)
          yield {error:"Raccolta incompleta"};
      } catch(e) { yield* problem(e,title); }
    });
    if (profile.highlight_reel_count > collections) yield {error:"Elenco evidenze incompleto"};
  } catch(e) { yield* problem(e,"Evidenze"); }
  try {
    const posts = new Set();
    yield* pages("feed/user/"+pk+"/","items",function* (post) {
      posts.add(post?.id || post?.pk);
      yield* media("Post",post);
    });
    if ((profile.media_count ?? profile.edge_owner_to_timeline_media?.count) > posts.size) yield {error:"Elenco post incompleto"};
  } catch(e) { yield* problem(e,"Post"); }
})
)SCI"
