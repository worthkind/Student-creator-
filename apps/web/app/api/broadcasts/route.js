import {buildBroadcastRoute} from '../../../../../packages/hosted-core/src/creator-broadcast-runtime.mjs';
export const runtime='nodejs';
export const dynamic='force-dynamic';
export async function POST(request){return buildBroadcastRoute()(request);}
