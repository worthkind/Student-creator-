'use client';
import Link from 'next/link';
import {useEffect,useRef,useState} from 'react';
import {useHostedAccount} from './HostedAccountProvider.jsx';
import TextPostPurchase from './TextPostPurchase.jsx';
import CanonicalTextEngagement from './CanonicalTextEngagement.jsx';
import {TextEngagementReportReview} from './HostedSocialWorkspace.jsx';
import {parseTextPrice,formatTextPrice} from '../lib/text-price.mjs';
const categories=['stories','entertainment','campus','events','projects','skills','technology','education','other'];
const empty={title:'',body:'',category:'stories',visibility:'students',rightsAttested:false,priceNaira:'0'};
const initial=()=>({...empty});
const errorText=e=>e?.status===409?'This item changed or the request conflicts. Refresh before trying again.':e?.status===403?'You do not have permission for this action.':e?.status===401?'Sign in again.':e?.status===422?'Check the fields and try again.':'The result could not be confirmed. Retry the same request or refresh.';
function Cards({rows,account,postId,checkout,onRefresh}){return <ul className="community-preview-list">{rows.map(p=><li key={p.id}><article className="panel"><p className="hint">{p.category} · <Link href={'/creators/'+encodeURIComponent(p.creatorId)}>{p.displayName} (@{p.handle})</Link> · {formatTextPrice(p.priceKobo)}</p><h3>{p.title}</h3>{p.accessAvailable===true&&typeof p.body==='string'?<p style={{whiteSpace:'pre-wrap',overflowWrap:'anywhere'}}>{p.body}</p>:p.priceKobo>0?(postId===p.id?<TextPostPurchase key={p.id+':'+p.version+':'+(account?.session.userId||'guest')} post={p} account={account} checkout={checkout} onRefresh={onRefresh}/>:<p><Link href={'/posts?postId='+encodeURIComponent(p.id)}>View paid post</Link></p>):<p className="hint"><Link href="/sign-in">Sign in</Link> with verified student membership to read the full post.</p>}{p.accessAvailable===true&&account?.session.state==='signed-in'&&process.env.NEXT_PUBLIC_STUDENT_CREATORS_CREATOR_POSTS_ENABLED==='true'&&<CanonicalTextEngagement key={p.id+':'+p.version+':'+account.session.userId} post={p} account={account}/>}</article></li>)}</ul>;}
function Feed({query,creatorId,postId,account,checkout,excludeIds}){
 const [rows,setRows]=useState(null),[error,setError]=useState(''),[retry,setRetry]=useState(0);
 const signed=account?.session.state==='signed-in';const requestRef=useRef(account?.creatorRequest);requestRef.current=account?.creatorRequest;
 useEffect(()=>{
  let active=true;const command={action:'discover',q:query,...(creatorId?{creatorId}:{}),...(postId?{postId,limit:1}:{})};
  setRows(null);setError('');
  async function load(){try{
   const result=signed?await requestRef.current('textPost',command):await fetch('/api/creator-posts',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify(command),cache:'no-store',credentials:'omit',redirect:'error',referrerPolicy:'no-referrer'}).then(async r=>{if(!r.ok)throw Object.assign(Error('UNAVAILABLE'),{status:r.status});return r.json();});
   if(!Array.isArray(result))throw Error('INVALID_RESPONSE');if(active)setRows(result);
  }catch(e){if(active)setError(errorText(e));}}
  void load();return()=>{active=false;};
 },[signed,query,creatorId,postId,retry]);
 const visibleRows=(rows??[]).filter(row=>!excludeIds.includes(row.id));
 if(rows?.length&&!visibleRows.length&&!error)return null;
 return <section className="feed-area" aria-label="Text posts"><div className="reference-feed-heading"><h2>{creatorId?'Published text portfolio':'Text posts'}</h2><Link href="/posts">Text post workspace</Link></div>{error?<><p role="alert">{error}</p><button className="quiet-button" onClick={()=>setRetry(n=>n+1)}>Retry</button></>:rows===null?<p role="status">Loading text posts…</p>:visibleRows.length?<Cards rows={visibleRows} account={account} postId={postId} checkout={checkout} onRefresh={()=>setRetry(n=>n+1)}/>:<p role="status" className="hint">No published text posts found.</p>}</section>;
}
export function TextPostFeed({query='',creatorId='',postId='',checkout=null,excludeIds=[]}){
 const account=useHostedAccount();const state=account?.session.state;
 if(state==='checking'||(state==='signed-in'&&!account.accountState))return <p role="status">Checking text post access…</p>;
 if(state==='unavailable')return <p role="status">Text post access is unavailable.</p>;
 if(state==='signed-in'&&account.accountState?.student!==true)return <p className="hint">Verified student membership is required to read text posts.</p>;
 return <Feed key={(account?.session.userId||'guest')+':'+query+':'+creatorId+':'+postId} account={account} query={query} creatorId={creatorId} postId={postId} checkout={checkout} excludeIds={excludeIds}/>;
}
function Editor({account,moderation=false,paidEnabled=false}){
 const [rows,setRows]=useState(null),[fields,setFields]=useState(initial),[editing,setEditing]=useState(null),[busy,setBusy]=useState(false),[error,setError]=useState(''),[notice,setNotice]=useState(''),[reason,setReason]=useState({}),[uncertain,setUncertain]=useState(false);
 const pending=useRef(null),running=useRef(false),requestRef=useRef(account.creatorRequest);requestRef.current=account.creatorRequest;
 async function load(){const result=await requestRef.current('textPost',{action:moderation?'queue':'own'});if(!Array.isArray(result))throw Error('INVALID_RESPONSE');setRows(result);}
 useEffect(()=>{let active=true;requestRef.current('textPost',{action:moderation?'queue':'own'}).then(result=>{if(active&&Array.isArray(result))setRows(result);}).catch(e=>{if(active)setError(errorText(e));});return()=>{active=false;};},[moderation]);
 async function mutate(command,retry=false){
  if(running.current||(!retry&&pending.current))return;
  running.current=true;setBusy(true);setError('');setNotice('');
  if(!retry)pending.current={...command,key:crypto.randomUUID()};
  try{const result=await requestRef.current('textPost',pending.current);if(!result?.id||!Number.isInteger(result.version))throw Error('INVALID_RESPONSE');pending.current=null;setUncertain(false);setNotice('Confirmed: '+result.status);setEditing(null);setFields(initial());try{await load();}catch(e){setRows(null);setError('Change confirmed, but the list could not be refreshed.');}}
  catch(e){if([401,403,404,409,422].includes(e?.status)){pending.current=null;setUncertain(false);}else setUncertain(true);setError(errorText(e));}
  finally{running.current=false;setBusy(false);}
 }
 const change=(name,value)=>setFields(old=>({...old,[name]:value}));
 return <section className="panel"><h2>{moderation?'Independent text post review':'Your text posts'}</h2>{!moderation&&<><p className="hint">Your original work remains yours. Approval is required before publication. Set up your public creator alias in <Link href="/studio">creator studio</Link> before creating a text post.</p><form className="form-stack" onSubmit={e=>{e.preventDefault();const {priceNaira,...draft}=fields;let price={};try{if(paidEnabled){const priceKobo=parseTextPrice(priceNaira);if(priceKobo>0&&draft.visibility==='private')throw Error('PRIVATE_PRICE');price={priceKobo};}}catch{setError('Enter zero or at least ₦200, up to ₦10,000,000. Paid posts cannot be private.');return;}void mutate({action:editing?'edit':'create',...(editing?{id:editing.id,version:editing.version}:{}),...draft,...price});}}><fieldset disabled={busy||uncertain}><legend>{editing?'Edit draft':'Create a draft'}</legend><label>Title<input value={fields.title} onChange={e=>change('title',e.target.value)} minLength={3} maxLength={160} required/></label><label htmlFor="creator-text-body">Post</label><textarea id="creator-text-body" rows={5} value={fields.body} onChange={e=>change('body',e.target.value)} minLength={3} maxLength={4000} required/><label>Category<select value={fields.category} onChange={e=>change('category',e.target.value)}>{categories.map(c=><option key={c}>{c}</option>)}</select></label><label>Visibility<select value={fields.visibility} onChange={e=>change('visibility',e.target.value)}><option value="students">Verified students</option><option value="public">Public preview; verified students can read</option><option value="private">Private after review</option></select></label>{paidEnabled&&<label>Viewing price (₦; zero is free)<input value={fields.priceNaira} onChange={e=>change('priceNaira',e.target.value)} inputMode="decimal" required/><span className="hint">Minimum paid price ₦200. The approved price and body are locked on publication.</span></label>}<label><input type="checkbox" checked={fields.rightsAttested} onChange={e=>change('rightsAttested',e.target.checked)} required/> I own or have permission to publish this work.</label><button className="primary-link">Save draft</button>{editing&&<button type="button" className="quiet-button" onClick={()=>{setEditing(null);setFields(initial());}}>Cancel edit</button>}</fieldset></form></>}
 {notice&&<p role="status">{notice}</p>}{error&&<p role="alert">{error}</p>}{uncertain&&<button type="button" className="primary-link" disabled={busy} onClick={()=>void mutate(null,true)}>Retry the same request</button>}
 <button type="button" className="quiet-button" disabled={busy||uncertain} onClick={()=>{setError('');load().catch(e=>setError(errorText(e)));}}>Refresh</button>
 {rows===null?<p role="status">No list loaded yet.</p>:rows.length===0?<p className="hint">{moderation?'No text posts awaiting review.':'No text posts yet.'}</p>:<ul className="review-list">{rows.map(p=><li key={p.id}><h3>{p.title}</h3><p className="hint">{p.status} · {p.visibility} · @{p.handle} · {formatTextPrice(p.priceKobo)}</p><p style={{whiteSpace:'pre-wrap',overflowWrap:'anywhere'}}>{p.body}</p>{!moderation&&['draft','rejected'].includes(p.status)&&<button type="button" className="quiet-button" disabled={busy||uncertain} onClick={()=>{setEditing(p);setFields({title:p.title,body:p.body,category:p.category,visibility:p.visibility,rightsAttested:false,priceNaira:String(p.priceKobo/100)});}}>Edit</button>}{!moderation&&p.status==='draft'&&<button type="button" className="primary-link" disabled={busy||uncertain} onClick={()=>void mutate({action:'submit',id:p.id,version:p.version})}>Submit for review</button>}{p.status!=='taken_down'&&<><label htmlFor={'text-review-reason-'+p.id}>Decision or removal reason</label><textarea id={'text-review-reason-'+p.id} value={reason[p.id]||''} maxLength={1000} onChange={e=>setReason({...reason,[p.id]:e.target.value})}/>{(moderation?['approve','reject','remove']:['remove']).map(action=><button type="button" key={action} className="quiet-button" disabled={busy||uncertain||(reason[p.id]||'').trim().length<5} onClick={()=>void mutate({action,id:p.id,version:p.version,reason:reason[p.id]})}>{action==='approve'?'Approve':action==='reject'?'Reject':'Remove'}</button>)}</>}</li>)}</ul>}
 </section>;
}
function WorkspaceForActor({account,paidEnabled}){
 const [mode,setMode]=useState('own'),[reviewAllowed,setReviewAllowed]=useState(null),[reviewError,setReviewError]=useState(false),[retry,setRetry]=useState(0);
 const requestRef=useRef(account.creatorRequest);requestRef.current=account.creatorRequest;
 useEffect(()=>{let active=true;setReviewAllowed(null);setReviewError(false);
  requestRef.current('textPost',{action:'queue_access'}).then(result=>{if(typeof result?.allowed!=='boolean')throw Error('INVALID_RESPONSE');if(active)setReviewAllowed(result.allowed);}).catch(()=>{if(active)setReviewError(true);});
  return()=>{active=false;};},[retry]);
 const reviewMode=mode==='review'&&reviewAllowed===true;
 return <div><nav aria-label="Text post workspace"><button type="button" className="quiet-button" aria-pressed={!reviewMode} onClick={()=>setMode('own')}>Your posts</button>{reviewAllowed===true&&<button type="button" className="quiet-button" aria-pressed={reviewMode} onClick={()=>setMode('review')}>Staff review</button>}</nav>{reviewError&&<p role="status">Review access could not be checked. <button type="button" className="quiet-button" onClick={()=>setRetry(n=>n+1)}>Retry access check</button></p>}{reviewMode?<Editor key="review" account={account} moderation/>:account.accountState.student?<Editor key="own" account={account} paidEnabled={paidEnabled}/>:<p className="hint"><Link href="/verification">Verify student membership</Link> to create.</p>}{reviewMode&&process.env.NEXT_PUBLIC_STUDENT_CREATORS_CREATOR_POSTS_ENABLED==='true'&&<TextEngagementReportReview allowed={reviewAllowed}/>}</div>;
}
export function TextPostWorkspace({paidEnabled=false}={}){
 const account=useHostedAccount();
 if(account?.session.state!=='signed-in')return <p className="hint"><Link href="/sign-in">Sign in</Link> to create or review posts.</p>;
 if(!account.accountState)return <p role="status">Checking creator access…</p>;
 return <WorkspaceForActor key={account.session.userId} account={account} paidEnabled={paidEnabled}/>;
}
