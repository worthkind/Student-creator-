import Link from 'next/link';
import {checkoutSettings} from '../../lib/checkout-ui-settings.mjs';
import {TextPostFeed,TextPostWorkspace} from '../TextPostWorkspace.jsx';
export const dynamic='force-dynamic';
export default async function PostsPage({searchParams}){
 const enabled=process.env.APP_DATA_MODE==='hosted'&&process.env.STUDENT_CREATORS_TEXT_POSTS_ENABLED==='true'&&process.env.STUDENT_CREATORS_TEXT_POSTS_SCHEMA_READY==='true';
 if(!enabled)return <main id="main" className="main"><h1>Text posts</h1><p role="status">Text posts are not available yet.</p><Link href="/">Back to discovery</Link></main>;
 const params=(await searchParams)||{};const creatorId=typeof params.creatorId==='string'?params.creatorId:'',query=typeof params.q==='string'?params.q:'',postId=typeof params.postId==='string'?params.postId:'';
 const paidEnabled=process.env.STUDENT_CREATORS_PAID_TEXT_ENABLED==='true';const checkout=paidEnabled?checkoutSettings():null;
 return <main id="main" className="main hosted-workspace"><Link href="/">Back to discovery</Link><h1>Text posts</h1>{!creatorId&&!postId&&<TextPostWorkspace paidEnabled={paidEnabled}/>}<TextPostFeed creatorId={creatorId} query={query} postId={postId} checkout={checkout}/></main>;
}
