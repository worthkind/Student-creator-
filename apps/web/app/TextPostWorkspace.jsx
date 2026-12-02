'use client';
import Link from 'next/link';
import {useCallback,useEffect,useRef,useState} from 'react';
import {useHostedAccount} from './HostedAccountProvider.jsx';
import {makeDraftKey} from '../lib/studio-workflow.mjs';
import {friendlyError} from '../lib/local-client.js';

function postError(error){const code=error?.code||error?.message;return code==='CREATOR_PROFILE_REQUIRED'?'Set up your public creator profile in the studio before publishing.':code==='HOSTED_SOCIAL_DISABLED'?'Text posts are not enabled in this environment yet. Nothing was published.':friendlyError(error);}
export default function TextPostWorkspace(){
 const account=useHostedAccount();
 return <ActorTextPostWorkspace key={account?.session.userId??'guest'}/>;
}
function ActorTextPostWorkspace(){
 const account=useHostedAccount(),request=useRef(account?.creatorRequest),postsRef=useRef([]),key=useRef(''),[text,setText]=useState(''),[visibility,setVisibility]=useState('public'),[posts,setPosts]=useState(null),[hasMore,setHasMore]=useState(false),[busy,setBusy]=useState(false),[error,setError]=useState(''),[notice,setNotice]=useState(''),[report,setReport]=useState(null),[reason,setReason]=useState('');
 request.current=account?.creatorRequest;
 postsRef.current=posts??[];
 const eligible=account?.session.state==='signed-in'&&account.accountState?.student===true;
 const featureEnabled=process.env.NEXT_PUBLIC_STUDENT_CREATORS_CREATOR_POSTS_ENABLED==='true';
 const load=useCallback(async(append=false)=>{
  if(!eligible||!featureEnabled)return;
  const current=append?postsRef.current.at(-1):null;
  setBusy(true);setError('');
  try{const result=await request.current('creatorPosts',{limit:30,...(current?{beforeCreatedAt:current.created_at,beforeId:current.id}:{})});if(!Array.isArray(result))throw Error('HOSTED_SOCIAL_UNAVAILABLE');setPosts(previous=>append?[...(previous??[]),...result]:result);setHasMore(result.length===30);}
  catch(e){setError(postError(e));if(!append)setPosts([]);}
  finally{setBusy(false);}
 },[eligible,featureEnabled]);
 useEffect(()=>{void load();},[load]);
 async function submit(event){
  event.preventDefault();if(!eligible||busy)return;
  setBusy(true);setError('');setNotice('');
  try{key.current||=makeDraftKey();const result=await request.current('creatorPost',{text,visibility,creationKey:key.current});if(typeof result?.id!=='string')throw Error('UNCONFIRMED');key.current='';setText('');setNotice(result.replayed?'Your earlier post was already saved.':'Your post is now shared.');await load(false);}
  catch(e){setError(e.message==='SECURE_RANDOM_UNAVAILABLE'?'Secure posting is unavailable in this browser. Open Worthkind over HTTPS.':postError(e));}
  finally{setBusy(false);}
 }
 async function submitReport(event){event.preventDefault();if(!report||busy)return;setBusy(true);setError('');
  try{const result=await account.creatorRequest('reportCreatorPost',{postId:report,reason});if(!result?.id)throw Error('UNCONFIRMED');setReport(null);setReason('');setNotice('Report sent for review.');}
  catch(e){setError(postError(e));}finally{setBusy(false);}
 }
 return <section className="panel" aria-labelledby="creator-post-title">
  <p className="eyebrow">CREATOR POSTS</p><h1 id="creator-post-title">Write a post</h1>
  <p className="hint">Share your skills, ideas, projects, events or experiences. Text only for now; photo uploads stay unavailable until safe scanning is connected.</p>
  {!featureEnabled?<p role="status" className="hint">Text posts are not enabled in this environment yet. Nothing can be published.</p>:!account?<p className="hint">Account services are unavailable.</p>:account.session.state!=='signed-in'?<p><Link className="primary-link" href="/sign-in">Sign in to create a post</Link></p>:!eligible?<p className="hint">Verified student membership is required to publish. <Link href="/verification">Check verification</Link></p>:<>
   <form className="form-stack" onSubmit={submit}>
    <label htmlFor="creator-post-text">Your post</label><textarea id="creator-post-text" value={text} onChange={event=>{setText(event.target.value);key.current='';}} minLength={3} maxLength={2000} rows={6} required disabled={busy} aria-describedby="creator-post-count creator-post-visibility"/>
    <p id="creator-post-count" className="hint">{text.trim().length}/2,000 characters</p>
    <label htmlFor="creator-post-visibility">Who can see this?</label><select id="creator-post-visibility" aria-describedby="creator-post-visibility-help" value={visibility} onChange={event=>{setVisibility(event.target.value);key.current='';}} disabled={busy}><option value="public">Public student community</option><option value="campus">Verified students at my institution</option></select>
    <p id="creator-post-visibility-help" className="hint">Visibility is enforced by the server. Blocking, creator restrictions, and campus membership still apply.</p>
    <button className="primary-link" disabled={busy||text.trim().length<3}>Share post</button>
   </form>
   {notice&&<p role="status">{notice}</p>}{error&&<p role="alert">{error}</p>}
   <div className="heading-row"><h2>Your creator feed</h2><button className="quiet-button" type="button" disabled={busy} onClick={()=>void load(false)}>Refresh</button></div>
   {busy&&posts===null?<p role="status">Loading posts…</p>:posts?.length?<><ul className="community-feed lesson-list">{posts.map(post=><li className="lesson" key={post.id}><p className="hint">{post.displayName} · @{post.handle} · {post.visibility==='campus'?'Campus':'Public'} · {new Date(post.created_at).toLocaleString()}</p><p className="community-text">{post.body}</p>{post.authorId!==account.session.userId&&<button className="quiet-button" type="button" disabled={busy} onClick={()=>{setReport(post.id);setReason('');}}>Report</button>}{report===post.id&&<form className="form-stack" onSubmit={submitReport}><label htmlFor={'creator-post-report-'+post.id}>Why are you reporting this post?</label><textarea id={'creator-post-report-'+post.id} value={reason} onChange={event=>setReason(event.target.value)} minLength={10} maxLength={1000} required disabled={busy}/><div className="button-row"><button className="secondary-link" disabled={busy}>Send report</button><button className="quiet-button" type="button" disabled={busy} onClick={()=>setReport(null)}>Cancel</button></div></form>}</li>)}</ul>{hasMore&&<button className="secondary-link" type="button" disabled={busy} onClick={()=>void load(true)}>Load older posts</button>}</>:posts?<p className="hint">No creator posts are visible yet. Be the first to share.</p>:null}
  </>}
 </section>;
}
