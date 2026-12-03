'use client';
import Link from 'next/link';
import {useEffect,useRef,useState} from 'react';
import {useHostedAccount} from './HostedAccountProvider.jsx';
import {CreatorTextCard} from './CreatorTextCard.jsx';

export function HostedCreatorTextPosts({creatorId}){
 const account=useHostedAccount();
 return <ActorCreatorTextPosts creatorId={creatorId} key={creatorId+':'+(account?.session.userId??'guest')}/>;
}
function ActorCreatorTextPosts({creatorId}){
 const account=useHostedAccount(),request=useRef(account?.creatorRequest),postsRef=useRef([]);
 const [posts,setPosts]=useState(null),[hasMore,setHasMore]=useState(false),[busy,setBusy]=useState(false),[error,setError]=useState('');
 const enabled=process.env.NEXT_PUBLIC_STUDENT_CREATORS_CREATOR_POSTS_ENABLED==='true';
 request.current=account?.creatorRequest;postsRef.current=posts??[];
 async function load(append=false){if(busy||!enabled||account?.session.state!=='signed-in'||account.accountState?.student!==true)return;const last=append?postsRef.current.at(-1):null;setBusy(true);setError('');try{const page=await request.current('creatorPostsByCreator',{creatorId,limit:30,...(last?{beforeCreatedAt:last.publishedAt,beforeId:last.id}:{})});if(!Array.isArray(page))throw Error('INVALID_POST_PAGE');setPosts(previous=>append?[...(previous??[]),...page]:page);setHasMore(page.length===30);}catch{setError('Student posts could not be loaded. Refresh and check your verification.');if(!append)setPosts([]);}finally{setBusy(false);}}
 useEffect(()=>{if(enabled&&account?.session.state==='signed-in'&&account.accountState?.student===true)void load();},[creatorId,enabled,account?.session.state,account?.session.userId,account?.accountState?.student]);
 return <section className="creator-profile-posts hosted-creator-text-posts" aria-labelledby="creator-text-posts-title"><h2 id="creator-text-posts-title">Creator posts</h2>
  {!enabled?<p className="hint">Student posts are not enabled in this environment yet.</p>:account?.session.state!=='signed-in'?<p className="hint">Sign in as a verified student to view public and eligible campus posts. <Link href="/sign-in">Sign in</Link></p>:account.accountState?.student!==true?<p className="hint">Creator posts are available to verified students. <Link href="/verification">Check verification</Link></p>:busy&&posts===null?<p role="status">Loading student posts…</p>:error&&posts?.length===0?<p role="alert">{error}</p>:posts?.length?<div className="hosted-creator-text-feed">{posts.map(post=><CreatorTextCard key={post.id} post={post} currentUserId={account.session.userId}/>)}</div>:posts?<p className="hint" role="status">No text posts are visible to your account.</p>:null}
  {error&&posts?.length>0&&<p role="alert">{error}</p>}{busy&&posts!==null&&<p role="status">Loading…</p>}{hasMore&&<button className="quiet-button" type="button" disabled={busy} onClick={()=>void load(true)}>Load older posts</button>}
 </section>;
}
