import Link from 'next/link';
import {broadcastUiEnabled} from '../../../../packages/hosted-core/src/creator-broadcast-runtime.mjs';
import CreatorBroadcastWorkspace from '../CreatorBroadcastWorkspace.jsx';
export const dynamic='force-dynamic';
export default function Broadcasts(){
 const enabled=broadcastUiEnabled(process.env);
 if(!enabled)return <main id="main" className="main"><h1>Creator broadcasts</h1><p role="status">Creator broadcasting is not available yet.</p><Link href="/">Back to discovery</Link></main>;
 return <CreatorBroadcastWorkspace integrity={process.env.STUDENT_CREATORS_LIVEKIT_CLIENT_INTEGRITY||''}/>;
}
