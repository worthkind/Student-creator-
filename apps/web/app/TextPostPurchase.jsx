'use client';
import {useEffect,useRef,useState} from 'react';
import Link from 'next/link';
import {readCheckoutResult} from '../lib/hosted-creator-client.mjs';
import {formatTextPrice} from '../lib/text-price.mjs';

// Only independent web checkout is offered. The existing live runtime owns
// terms, price, idempotency, provider URL validation and settlement.
export default function TextPostPurchase({post,account,checkout,onRefresh}){
 const [accepted,setAccepted]=useState(false),[busy,setBusy]=useState(false),[error,setError]=useState(''),[order,setOrder]=useState(null);
 const key=useRef(''),running=useRef(false),activeActor=useRef(account?.session.userId);activeActor.current=account?.session.userId;
 const mounted=useRef(false);useEffect(()=>{mounted.current=true;return()=>{mounted.current=false;};},[]);
 if(!account||account.session.state!=='signed-in')return <p><Link href="/sign-in">Sign in</Link> with verified student membership to purchase viewing access.</p>;
 if(!checkout||checkout.mode!=='live'||!checkout.terms)return <p role="status">Checkout for this text post is not enabled.</p>;
 async function start(){
  if(running.current||!accepted||order?.authorizationUrl||order?.status==='paid')return;
  running.current=true;setBusy(true);setError('');const actor=account.session.userId;
  try{
   const rows=await account.creatorRequest('textPost',{action:'discover',postId:post.id,limit:1});
   if(!mounted.current||activeActor.current!==actor)return;
   if(!Array.isArray(rows)||rows.length!==1||rows[0].id!==post.id||rows[0].priceKobo!==post.priceKobo||typeof rows[0].accessAvailable!=='boolean')throw Error('PRICE_UNCONFIRMED');
   if(rows[0].accessAvailable){onRefresh();return;}
   key.current||=crypto.randomUUID();
   const result=readCheckoutResult(await account.creatorRequest('liveCheckout',{lessonId:post.id,creationKey:key.current,termsVersion:checkout.terms.version}));
   if(mounted.current&&activeActor.current===actor)setOrder(result);
  }catch{if(mounted.current&&activeActor.current===actor)setError('Checkout could not be confirmed. Retry the same request, or check your purchase history. Do not send a second payment.');}
  finally{running.current=false;if(mounted.current)setBusy(false);}
 }
 return <section className="panel" aria-label="Text post purchase"><h3>Purchase viewing access</h3><p>{formatTextPrice(post.priceKobo)}. The creator retains copyright. Check the final amount on Paystack.</p>
  <details><summary>Purchase terms ({checkout.terms.version})</summary><p className="purchase-terms">{checkout.terms.text}</p></details>
  <label><input type="checkbox" checked={accepted} disabled={busy||Boolean(order)} onChange={e=>setAccepted(e.target.checked)}/> I accept the purchase terms.</label>
  <button className="primary-link" type="button" disabled={busy||!accepted||Boolean(order?.authorizationUrl)||order?.status==='paid'} onClick={()=>void start()}>{busy?'Checking…':'Request secure checkout'}</button>
  {order&&<p>Order ID: <code>{order.orderId}</code></p>}{order?.authorizationUrl?<a className="primary-link" href={order.authorizationUrl} rel="noreferrer" referrerPolicy="no-referrer">Continue to Paystack</a>:order&&<p role="status">Order status: {order.status}. This does not grant access.</p>}
  {error&&<p role="alert">{error}</p>}
  <p className="hint">Returning from Paystack does not unlock content. The server verifies payment and the current entitlement.</p><button type="button" className="quiet-button" disabled={busy} onClick={onRefresh}>Check access again</button> <Link href="/purchases">Purchase history</Link>
 </section>;
}
