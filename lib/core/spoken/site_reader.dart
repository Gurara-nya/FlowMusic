import 'dart:convert';

import 'catalog.dart';
import 'ximalaya_site.dart';

enum SiteAction {
  catalog,
  status,
  selectEpisode,
  play,
  pause,
  previous,
  next,
  seek,
  pageBack,
  pageForward,
  startPage,
}

/// One-way queries on public catalogue pages and the user's subscription
/// list. No network interception or JavaScript -> application handler. Media
/// stays with Ximalaya; only the official player can start the audio.
String? siteRequest(
  Uri origin,
  SiteAction op, {
  SpokenRef? episode,
  int? seconds,
}) {
  if (!canReadCatalog(origin)) return null;
  if (op == SiteAction.selectEpisode && episode?.kind != SpokenKind.episode) {
    return null;
  }
  if (op == SiteAction.seek &&
      (seconds == null || seconds < 0 || seconds > 360000)) {
    return null;
  }
  final arg = jsonEncode({
    'action': op.name,
    'path': origin.path,
    'host': origin.host,
    if (episode != null) 'key': episode.key,
    'seconds': ?seconds,
  });
  final body = op == SiteAction.catalog ? _catalog : _transport;
  return '(function(req){\n$_scope\n$body\n})($arg)';
}

const _scope = r'''
'use strict';
if (window !== window.top || location.protocol!=='https:' ||
    !['www.ximalaya.com','m.ximalaya.com'].includes(location.host) ||
    location.host!==req.host || location.pathname!==req.path) return null;
const path = location.pathname;
const kind = path==='/'?'home':path==='/my/subscribed'?'subscriptions':
  /^\/search\/[^/]+\/?$/.test(path)?'search':
  /^\/(album|sound)\/[1-9]\d{0,14}\/?$/.test(path)?path.split('/')[1]:null;
if(!kind)return null;
const all=(root,query)=>root?Array.from(root.querySelectorAll(query)):[];
const one=(root,query)=>root?root.querySelector(query):null;
const visible=e=>!!(e && e.getClientRects().length && getComputedStyle(e).visibility!=='hidden');
const first=(root,q)=>all(root,q).find(visible);
const clean=(s,n=128)=>String(s||'').replace(/\s+/g,' ').trim().slice(0,n);
const text=(e,n)=>visible(e)?clean(e.innerText,n):'';
const key=e=>{
  if(!e || e.protocol!=='https:' || !['www.ximalaya.com','m.ximalaya.com'].includes(e.host))return '';
  const m=e.pathname.match(/^\/((?:album|sound)\/[1-9]\d{0,14})\/?$/);
  return m?m[1]:'';
};
const pic=el=>{
  const img=first(el,'img');
  if(!img)return '';
  try{
    const u=new URL(img.currentSrc||img.src,location.href);
    if(u.protocol==='https:' && /^(?:image[a-z0-9-]*|fdfs|pic)\.(?:xmcdn\.com|ximalaya\.com)$/.test(u.host))return u.origin+u.pathname;
  }catch(e){}
  return '';
};
const guarded=first(document,'input[type=password],iframe[src*="passport.ximalaya.com"],[role=dialog],[aria-modal=true],.login-modal,.captcha,.verify-dialog');
const controls=Array.from(document.elementsFromPoint(innerWidth/2,innerHeight/2));
const restriction=controls.some(e=>{
  if(e===document.body||e===document.documentElement)return false;
  const rect=e.getBoundingClientRect();
  if(rect.height>innerHeight*.9 && getComputedStyle(e).position!=='fixed')return false;
  const label=text(e,230);
  return /试听已结束|试听结束|需要登录|登录后收听|请先登录|购买后收听|开通会员后|本集需|收听完整内容|安全验证|请完成验证/.test(label);
});
if(guarded||restriction)return JSON.stringify({guarded:true,restricted:restriction});
const player=first(document,'.xm-player');
const audio=Array.from(document.querySelectorAll('audio')).find(e=>!e.paused) || document.querySelector('audio');
const rowOf=a=>a.closest('.search-album,.track-item,.album-wrapper-card,li,.item,.album-item,tr')||a.parentElement;
const playInRow=r=>first(r,'.icon-wrapper,.play-btn,.play-button,[aria-label="播放"],[title="播放"],.play-icon');
const mainButton=first(document,'.album-detail .play-btn,.detail-info .play-btn,.play-btn,.play-icon,[aria-label="播放全部"],[title="播放全部"]');
const pager=dir=>all(document,'a,button,li[role=button]').find(e=>visible(e) &&
 !e.disabled && e.getAttribute('aria-disabled')!=='true' && !/disabled/.test(e.className) &&
 [text(e,10),e.title,e.getAttribute('aria-label')].includes(dir>0?'下一页':'上一页'));
''';

const _catalog = r'''
const titleNode=first(document,'h1.title,h1,.album-title,.sound-title');
const response={kind,rows:[]};
if(kind==='search'){
  try{ response.label=decodeURIComponent(path.split('/')[2]); } catch(e){return null;}
  if(first(document,'.error-404,.not-found,[class*="error-page"],[class*="page-404"]') ||
     /页面[不已错无法]|未找到该页/.test(document.title))return JSON.stringify({unavailable:true});
}
if(kind==='album'||kind==='sound'){
  response.key=path.split('/').slice(1,3).join('/');
  response.title=text(titleNode);
  const header=titleNode && (titleNode.closest('.detail-info,.album-info,.album-detail,.sound-info,.album-header,article') || titleNode.parentElement.parentElement);
  response.image=pic(header) || pic(first(document,'.album-cover,.cover,.album-info,.sound-cover,.detail-cover')) ||
     pic(first(document,'main,article,.album-detail,.sound-detail'));
  response.subtitle=text(first(header,'a[href*="/zhubo/"],.author,.anchor-name,.nickname'));
  response.summary=text(first(document,'article.intro,.album-intro article,.album-desc,.sound-intro,.detail-intro'),460);
  response.play=!!mainButton;
  const headerCount=text(first(document,'.sound-list-wrapper,[class*="sound-list"],[class*="tab-header"]'),120).match(/(?:声音|节目|分集)\s*[(（]?\s*(\d+)/);
  if(headerCount)response.countLabel=headerCount[1];
}
if(kind==='subscriptions'){
  const head=first(document,'h1,h2,.sub-title,.my-subscribe,.my-subscription,.subscription-list');
  response.confirmed=!!(head && /我的订阅/.test(text(head))) || /我的订阅/.test(document.title);
}
const anchors=all(document,'a[href]').filter(e=>key(e)&&visible(e)&&!e.closest('.xm-player,header,footer,nav,.xm-player-case,.recommend-side'));
const listing=kind==='album'?first(document,'.sound-list,.sound-list-wrapper,.track-list'):null;
const byKey=new Map();
for (const a of anchors.slice(0,500)){
  const id=key(a);
  if(id===response.key)continue;
  const isAlbum=id.startsWith('album/');
  if(kind==='subscriptions'&&!isAlbum)continue;
  if(listing && !listing.contains(a))continue;
  if(kind==='album' && (isAlbum || (!a.closest('.sound-list,.track-list,[class*="sound-list"],[class*="track-list"],[class*="album-list"],.sound-item') && !a.closest('li'))))continue;
  if(kind==='search' && location.host==='www.ximalaya.com' &&
    !a.closest('.search-album,.search-album-box,.search-sound-list,.seosearch-page,.search-result,.search-content,[class*="search-result"],[class*="searchResult"]'))continue;
  const row=rowOf(a);
  const info=byKey.get(id)||{key:id,title:'',subtitle:'',image:'',duration:'',play:false};
  const links=all(row,'a[href]').filter(e=>key(e)===id && visible(e));
  const named=links.find(e=>text(e)&&!/^(\d+[,.]?\d*万?|播放|试听|免费)$/.test(text(e)));
  const label=first(row,isAlbum?'.album-title,.album-name,h3,h4,.title,.tit,.name':'.track-title,.text a .title,.sound-title,.title,h4');
  const img=first(row,'img');
  const title=text(label)||clean(named && named.title)||text(named)||clean(a.title)||clean(img&&img.alt);
  const lines=String(row&&row.innerText||'').split(/[\r\n]+/).map(s=>clean(s)).filter(Boolean);
  const meaningful=s=>s&&!/^[\d.,/:\-\s]+[万亿]?$|^(免费|播放|试听|会员|VIP)$/.test(s);
  const chosen=meaningful(title)?title:lines.find(meaningful);
  if(chosen && (!info.title || (named===a && title)))info.title=chosen;
  const sub=first(row,'.track-album-title,.anchor-name,.anchor,.track-anchor-nickname,.nickname,.author,.sub-title,.time,a[href*="/zhubo/"]');
  const subText=text(sub,60)||lines.find(s=>s!==info.title&&meaningful(s)&&s.length<58);
  if(subText&&subText!==info.title&&!info.subtitle)info.subtitle=subText;
  if(!info.image)info.image=pic(row);
  const duration=lines.join(' ').match(/\b(?:\d{1,3}:)?\d{1,3}:[0-5]\d\b/);
  if(duration)info.duration=duration[0];
  if(!isAlbum && playInRow(row))info.play=true;
  byKey.set(id,info);
}
response.rows=Array.from(byKey.values()).filter(r=>r.title).slice(0,180);
if(kind==='search' && !response.rows.length && /404|页面无法访问|页面不存在/.test(text(document.body,220)))return JSON.stringify({unavailable:true});
if(kind==='subscriptions'&&response.rows.length && !first(document,'.not-found,.error-404,.error-page'))response.confirmed=true;
response.more=!!pager(1);response.previous=!!pager(-1);
return JSON.stringify(response);
''';

const _transport = r'''
const tap=e=>{
 if(!visible(e) || e.disabled || e.getAttribute('aria-disabled')==='true' || e.closest('[aria-disabled=true],.disabled,.is-disabled'))return false;
 e.click();return true;
};
const clock=s=>s?s.split(':').reduce((v,p)=>60*v+Number(p),0):0;
const times=(text(first(player,'.xm-player-playtime'))||'').match(/\b(?:\d+:)?\d+:\d\d\b/g)||[];
const seconds=audio&&Number.isFinite(audio.duration)?audio.duration:clock(times[1]);
const pos=audio&&Number.isFinite(audio.currentTime)?audio.currentTime:clock(times[0]);
const toggle=first(player,'.xm-player-btns .pause,.xm-player-btns .play,[aria-label="暂停"],[title="暂停"]');
const playing=audio ? (!audio.paused&&!audio.ended) :
  !!(toggle && (toggle.classList.contains('pause') || toggle.title==='暂停' || toggle.getAttribute('aria-label')==='暂停'));
const progress=first(player,'.xm-player-progress');
const title=first(player,'.xm-player-body-title a,.fm-title,.xm-player-body-title');
let ok=false;
switch(req.action){
 case 'status': {
   const label = text(title)||clean(navigator.mediaSession && navigator.mediaSession.metadata && navigator.mediaSession.metadata.title);
   const detail=first(player,'a[href*="/sound/"]');
   return JSON.stringify({title:label,key:key(detail),image:pic(first(player,'.xm-player-cover')),
     position:Math.round(pos*1000),duration:Math.round(seconds*1000),playing,
     ready:!!(label && (playing || seconds>0) && (audio||toggle)),
     seek:!!(seconds>0 && (progress||audio)),
     next:!!first(player,'.xm-player-btns .next'),previous:!!first(player,'.xm-player-btns .prev')});
 }
 case 'selectEpisode':{
   if(!/^sound\/[1-9]\d{0,14}$/.test(req.key))break;
   const a=all(document,'a[href]').find(e=>key(e)===req.key&&visible(e)&&!e.closest('.xm-player'));
   if(a)ok=tap(playInRow(rowOf(a)));
   break;
 }
 case 'startPage':
   if(kind==='album'||kind==='sound')ok=tap(mainButton);
   break;
 case 'pause':
 case 'play': {
   const want=req.action==='play';
   if(want===playing){ok=true;break;}
   if(audio){
     if(want){audio.play().catch(()=>{});}else{audio.pause();}
     ok=true;
   }else if(toggle)ok=tap(toggle);
   break;
 }
 case 'previous':ok=tap(first(player,'.xm-player-btns .prev'));break;
 case 'next':ok=tap(first(player,'.xm-player-btns .next'));break;
 case 'pageBack':ok=tap(pager(-1));break;
 case 'pageForward':ok=tap(pager(1));break;
 case 'seek': {
    if(!Number.isSafeInteger(req.seconds)||req.seconds<0||seconds<=0)break;
    const target=Math.min(req.seconds,seconds);
    if(audio && audio.seekable && audio.seekable.length){
      audio.currentTime=target;ok=true;
    }else if(progress){
      const r=progress.getBoundingClientRect();
      if(r.width>1){
        progress.dispatchEvent(new MouseEvent('click',{bubbles:true,cancelable:true,view:window,
          clientX:r.left+r.width*target/seconds,clientY:r.top+r.height/2}));
        ok=true;
      }
    }
    break;
 }
}
return JSON.stringify({ok});
''';
