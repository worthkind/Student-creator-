'use client';
import {useEffect,useRef} from 'react';
import {useRouter} from 'next/navigation';
import {useHostedAccount} from './HostedAccountProvider.jsx';
// Existing purchase history links to /lessons/<canonical ID>. Route a
// currently discoverable text target to its dedicated page. Never infer
// an entitlement from the order link; the text endpoint reauthorizes it.
export default function TextPostHistoryFallback({contentId,children}){
 const account=useHostedAccount(),router=useRouter(),request=useRef(account?.creatorRequest);request.current=account?.creatorRequest;
 const actor=account?.session.state==='signed-in'&&account.accountState?.student===true?account.session.userId:null;
 useEffect(()=>{if(!actor||!request.current||!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(contentId))return;
  let active=true;request.current('textPost',{action:'discover',postId:contentId,limit:1}).then(rows=>{if(active&&Array.isArray(rows)&&rows.length===1&&rows[0].id===contentId&&rows[0].status==='published'&&Number.isSafeInteger(rows[0].priceKobo)&&rows[0].priceKobo>=20000)router.replace('/posts?postId='+encodeURIComponent(contentId));}).catch(()=>{});
  return()=>{active=false;};
 },[actor,contentId,router]);
 return children;
}
