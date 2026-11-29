'use client';
import Link from 'next/link';
import {useEffect,useMemo,useRef,useState} from 'react';
import {api,friendlyError} from '../lib/local-client.js';
import {savedIdsFromLessons,afterBookmarkRequest} from '../lib/bookmark-state.mjs';
const relative=(date)=>{if(!date)return 'Recently';const d=new Date(date);return Number.isNaN(d.valueOf())?'Recently':d.toLocaleDateString('en-NG',{day:'numeric',month:'short',year:'numeric'});};
const alias=(id)=>'Student creator · '+String(id||'').slice(0,5).toUpperCase();
function Post({post,onSave,saved,pending,busy,canPlay}){
 const paid=(post.priceKobo??0)>=20000;
 const priceText=paid?'₦'+(post.priceKobo/100).toLocaleString('en-NG'):'Free';
 const detail='/lessons/'+post.id;
 const destination=paid||!post.hasVideo?detail:canPlay?'/watch/'+post.id:'/sign-in';
 return <article className="creator-post discovery-card" aria-label={post.title}>
   <Link prefetch={false} className={'discovery-media '+(post.hasVideo?'video-preview':'note-preview')} href={destination} aria-label={(post.hasVideo?(paid?'View paid access: ':canPlay?'Watch video: ':'Sign in to watch: '):'Read post: ')+post.title}>
     <svg viewBox="0 0 24 24" width="28" height="28" fill="none" stroke="currentColor" strokeWidth="1.5" aria-hidden="true">{post.hasVideo?<path d="m9 5 11 7-11 7z" fill="currentColor"/>:<><rect x="5" y="3" width="14" height="18" rx="2"/><path d="M8 8h8M8 12h8M8 16h5"/></>}</svg>
     <span className="discovery-media-type">{post.hasVideo?'Video':'Student work'}</span>
     <span className={'discovery-price '+(paid?'is-paid':'')}>{priceText}</span>
   </Link>
   <div className="post-content discovery-copy">
     <h3><Link prefetch={false} href={detail}>{post.title}</Link></h3>
     <div className="discovery-byline"><Link prefetch={false} href={'/creators/'+post.creatorId} className="post-handle">{alias(post.creatorId)}</Link><span>{post.institutionName} · {relative(post.publishedAt)}</span></div>
     {!post.hasVideo&&post.previewText&&<p className="discovery-excerpt">{post.previewText}</p>}
   </div>
   <div className="post-actions"><Link prefetch={false} href={detail}>View post</Link>{post.hasVideo&&<Link prefetch={false} href={'/watch/'+post.id}>Watch</Link>}<Link prefetch={false} href={'/messages/'+post.creatorId}>Message creator</Link><button disabled={busy} onClick={()=>onSave(post.id)} type="button" aria-pressed={saved}>{pending?'Updating…':saved?'Saved':'Save'}</button></div>
 </article>;
}
export default function FeedExperience({posts=[],ready=true}){
 const [tab,setTab]=useState('all'),[campus,setCampus]=useState(''),[saved,setSaved]=useState([]),[pending,setPending]=useState(null),[error,setError]=useState(''),[following,setFollowing]=useState([]),[canPlay,setCanPlay]=useState(false),[visibleCount,setVisibleCount]=useState(12),[followingLoading,setFollowingLoading]=useState(false);
 const followingRequest=useRef(0),saveInProgress=useRef(false);
 useEffect(()=>{
   let active=true;
   api('my/bookmarks').then(({lessons})=>{
     if(active)setSaved(savedIdsFromLessons(lessons));
   }).catch(()=>{/* Signed-out visitors can still browse public posts. */});
   api('me').then(({user})=>{if(active)setCanPlay(Boolean(user?.role==='student'&&user?.verifiedAt&&!user?.suspended));}).catch(()=>{});
   return ()=>{active=false;};
 },[]);
 const campuses=useMemo(()=>[...new Set(posts.map(post=>post.institutionName).filter(Boolean))].sort((a,b)=>a.localeCompare(b)),[posts]);
 const shown=useMemo(()=>posts.filter(post=>{
   if(campus&&post.institutionName!==campus)return false;
   if(tab==='following'&&!following.includes(post.creatorId))return false;
   if(tab==='video'&&!post.hasVideo)return false;
   if(tab==='free'&&(post.priceKobo??0)>0)return false;
   return true;
 }),[tab,posts,following,campus]);
 async function selectTab(key){
   const request=++followingRequest.current;
   setTab(key);setError('');setVisibleCount(12);setFollowingLoading(key==='following');
   if(key==='following'){
     try{const response=await api('following');if(request===followingRequest.current)setFollowing(Array.isArray(response.creators)?response.creators:[]);}
     catch(err){if(request===followingRequest.current){setFollowing([]);setError(friendlyError(err));}}
     finally{if(request===followingRequest.current)setFollowingLoading(false);}
   }
 }
 async function save(id){
   if(saveInProgress.current)return;
   saveInProgress.current=true;
   const alreadySaved=saved.includes(id);
   setError('');setPending(id);
   try{
     await api(`lessons/${id}/${alreadySaved?'unbookmark':'bookmark'}`,{method:'POST',body:{}});
     setSaved(list=>afterBookmarkRequest(list,id,alreadySaved));
   }catch(e){setError(friendlyError(e));}
   finally{saveInProgress.current=false;setPending(null);}
 }
 return <section aria-labelledby="feed-title" className="feed-area">
   <div className="feed-heading"><div><h2 id="feed-title">Creator feed<span className="heading-spark">✳</span></h2></div><Link href="/studio" className="post-create">＋ Create post</Link></div>
   <div className="feed-toolbar"><div role="group" aria-label="Filter posts" className="feed-tabs">{[['all','Latest'],['following','Following'],['video','Videos'],['free','Free to watch']].map(([key,label])=><button type="button" key={key} onClick={()=>selectTab(key)} className={tab===key?'active':''} aria-pressed={tab===key}>{label}</button>)}{campuses.length>0&&<select className="feed-campus-select" aria-label="Filter by campus" value={campus} onChange={e=>{setCampus(e.target.value);setVisibleCount(12);}}><option value="">All campuses</option>{campuses.map(name=><option key={name} value={name}>{name}</option>)}</select>}</div></div>
   <div className="reference-feed-heading"><h2>{tab==='following'?'Following creators':tab==='all'?'Latest from creators':tab==='video'?'Videos':'Free to watch'}</h2></div>
   {error&&<p className="feed-notice" role="alert">{error} <Link href="/sign-in">Sign in</Link></p>}
   {!ready?<div className="feed-empty"><h3>Feed temporarily unavailable</h3><p>Please try again later.</p></div>:followingLoading?<p className="status" role="status">Loading followed creators…</p>:shown.length? <><div className="post-stack">{shown.slice(0,visibleCount).map(post=><Post post={post} key={post.id} onSave={save} pending={pending===post.id} busy={pending!==null} saved={saved.includes(post.id)} canPlay={canPlay}/>)}</div>{shown.length>visibleCount&&<div className="feed-more"><button className="secondary-link" type="button" onClick={()=>setVisibleCount(n=>n+12)}>Show more posts</button></div>}</>:<div className="feed-empty"><h3>{posts.length?'Nothing here yet':'No creator posts yet'}</h3><p>{posts.length?'Try another feed filter.':'Stories, videos and other creator posts will show here when published.'}</p><div className="empty-buttons"><Link href="/studio" className="creator-btn filled">Create a post ↗</Link></div></div>}
 </section>;
}
