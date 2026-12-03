'use client';
import {useEffect,useRef,useState} from 'react';
import {CreatorTextCard} from './CreatorTextCard.jsx';

export default function CanonicalTextEngagement({post,account}){
 const [stats,setStats]=useState(null),[failed,setFailed]=useState(false),[retry,setRetry]=useState(0);
 const request=useRef(account.creatorRequest);request.current=account.creatorRequest;
 useEffect(()=>{
  let active=true;setStats(null);setFailed(false);
  request.current('creatorPostEngagement',{postId:post.id}).then(result=>{
   if(typeof result?.likedByMe!=='boolean'||!Number.isSafeInteger(result.likesCount)||result.likesCount<0||!Number.isSafeInteger(result.commentsCount)||result.commentsCount<0)throw Error('UNCONFIRMED_ENGAGEMENT');
   if(active)setStats(result);
  }).catch(()=>{if(active)setFailed(true);});
  return()=>{active=false;};
 },[post.id,retry]);
 if(failed)return <p role="status">Reactions and comments could not be checked. <button type="button" className="quiet-button" onClick={()=>setRetry(value=>value+1)}>Retry engagement</button></p>;
 if(!stats)return <p role="status">Checking reactions and comments…</p>;
 return <CreatorTextCard key={post.id+':'+retry} post={{...post,...stats}} currentUserId={account.session.userId} engagementOnly/>;
}
