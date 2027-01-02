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
    const iterator = archive('example','42');
    let reply;
    while(true) {
        const {value,done} = iterator.next(reply);
        if(done) break;
        reply = undefined;
        if(!value.request) {entries.push(value);continue;}
        paths.push(value.request);
        reply = responses.shift();
        if(reply instanceof Error) reply={failure:reply.message,fatal:reply.fatal};
        if(reply?.data) reply=reply.data;
    }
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
test('native user info, HD avatar and account mismatch',async ()=>{
    const {paths,entries}=await collect([{user:{username:'Example',pk:42,hd_profile_pic_url_info:{url:'hd'}}},{tray:[]},{items:[]}]);
    assert.deepEqual(paths,['users/42/info/','highlights/42/highlights_tray/','feed/user/42/']);
    assert.equal(entries[0].url,'hd');
    await assert.rejects(collect([{user:{username:'Example',pk:43}}]),/verificato/);
});
test('segnala quando Instagram restituisce meno elementi di quelli dichiarati', async ()=>{
    const user = {...profile.data.user,highlight_reel_count:1,edge_owner_to_timeline_media:{count:5}};
    const {entries} = await collect([{data:{user}},{tray:[]},{items:[picture]}]);
    assert.deepEqual(entries.filter(x=>x.error).map(x=>x.error),['Elenco evidenze incompleto','Elenco post incompleto']);
});
test('native flow never opens a web login',()=>{
    const source=fs.readFileSync(dir+'ProfileArchive.xm','utf8');
    assert.doesNotMatch(source+engine,/WKWebView|web_profile_info|www\.instagram|accounts\/login|fetch\(/);
    assert.match(source,/IGScopedNetworker/);
});
test('second highlights page and duplicate titles',async ()=>{
    const tray=id=>[{id:'highlight:'+id,title:'Mare',cover_media:{cropped_image_version:{url:'cover'}}}];
    const reel=id=>({reels:{['highlight:'+id]:{items:[picture]}}});
    const {paths,entries}=await collect([profile,{tray:tray(1),more_available:true,next_max_id:'X'},reel(1),{tray:tray(2)},reel(2),{items:[]}]);
    assert.equal(paths[3],'highlights/42/highlights_tray/?max_id=X');
    assert.equal(entries[3].path,'Evidenze/Mare_2/copertina');
});
