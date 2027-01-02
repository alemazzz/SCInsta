const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const dir = __dirname + '/../src/Features/Media/';
const engine = fs.readFileSync(dir+'ProfileArchiveJS.hpp','utf8').split('R"SCI(')[1].split(')SCI"')[0];
const archive = Function('return '+engine.trim())();
const profile = {data:{user:{username:'Example',id:'42',profile_pic_url_hd:'avatar'}}};
const picture = {id:'1234567890123456789_42',image_versions2:{candidates:[
    {width:2,height:2,url:'small'}, {width:5,height:4,url:'large'}]}};
const video = {id:'33',media_type:2,video_versions:[{url:'movie'}]};
async function collect(responses) {
    const paths = [], entries = [];
    for await (const event of archive('example', async path => {
        paths.push(path);
        const response = responses.shift();
        if (response instanceof Error) throw response;
        return response;
    })) entries.push(event);
    assert.equal(responses.length,0);
    return {paths, entries};
}

test('avatar, copertina, storie, carosello, paginazione e duplicati', async ()=>{
    const {entries,paths} = await collect([profile,
        {tray:[{id:'highlight:123',title:'Mare / 2026',cover_media:{cropped_image_version:{url:'cover'}}}]},
        {reels:{'highlight:123':{items:[picture,video]}}},
        {items:[{id:'77',carousel_media:[picture,video]}],more_available:true,next_max_id:'a+b'},
        {items:[picture,picture]}]);
    assert.deepEqual(entries.map(x=>x.url),['avatar','cover','large','movie','large','movie','large']);
    assert.equal(entries[3].video,true);
    assert.equal(entries[1].path,'Evidenze/Mare_2026_123/copertina');
    assert.equal(entries[4].path,'Post/77_01_1234567890123456789_42');
    assert.equal(paths[2],'feed/reels_media/?reel_ids=highlight%3A123');
    assert.equal(paths[4],'feed/user/42/?max_id=a%2Bb');
});
test('nessuna anteprima al posto di un video mancante', async ()=>{
    const {entries} = await collect([profile,{tray:[]},{items:[{...picture,media_type:2}]}]);
    assert.ok(entries[1].error);
});
test('errore sulle evidenze non blocca i post', async ()=>{
    const {entries} = await collect([profile,Error('HTTP 404'),{items:[video]}]);
    assert.match(entries[1].error,/404/);
    assert.equal(entries[2].url,'movie');
});
test('ferma la paginazione circolare', async ()=>{
    const page = {items:[picture],more_available:true,next_max_id:'A'};
    const {entries} = await collect([profile,{tray:[]},page,page]);
    assert.match(entries.at(-1).error,/Paginazione/);
});
test('arresto su limite o profilo errato', async ()=>{
    await assert.rejects(collect([profile,Object.assign(Error('429'),{fatal:true})]),/429/);
    await assert.rejects(collect([{data:{user:{id:'10',username:'altro'}}}]),/verificato/);
});
test('il codice inviato a WebKit restituisce un elemento alla volta',async ()=>{
    const source = fs.readFileSync(dir+'ProfileArchive.xm','utf8');
    const setup = source.split('NSString *setup = ')[1].split(',SCIEngine];')[0]
        .match(/"(?:[^"\\]|\\.)*"/g).map(s=>JSON.parse(s)).join('').replace('%s',()=>engine);
    const step = JSON.parse(source.split('NSString *script = @')[1].split('";')[0]+'"');
    const AsyncFunction = (async()=>{}).constructor;
    const context = {}, replies = [profile,{tray:[]},{items:[]}];
    const run = script => new AsyncFunction('name','globalThis','location','fetch','setTimeout',script)(
        'example',context,{origin:'https://www.instagram.com'},
        async ()=>({ok:true,json:async()=>replies.shift()}), (f,ms)=>ms===900 && f());
    assert.equal((await run(setup+step)).value.url,'avatar');
    assert.equal((await run(step)).done,true);
});
test('segnala quando Instagram restituisce meno elementi di quelli dichiarati', async ()=>{
    const user = {...profile.data.user,highlight_reel_count:1,edge_owner_to_timeline_media:{count:5}};
    const {entries} = await collect([{data:{user}},{tray:[]},{items:[picture]}]);
    assert.deepEqual(entries.filter(x=>x.error).map(x=>x.error),['Elenco evidenze incompleto','Elenco post incompleto']);
});
