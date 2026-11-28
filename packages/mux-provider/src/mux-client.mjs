import {readBoundedGatewayResponse} from '../../platform-core/src/bounded-response.mjs';

const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const ID=/^[A-Za-z0-9_-]{6,128}$/;
const unavailable=()=>new Error('Mux video unavailable');

function validOrigin(value){
 try{const u=new URL(value);return u.protocol==='https:'&&u.origin===value&&!u.username&&!u.password&&!!u.hostname;}catch{return false;}
}

export function safeUploadUrl(value){
 try{const u=new URL(value);if(u.protocol!=='https:'||u.username||u.password||u.port||u.hash||!u.search||
 !(u.hostname==='storage.googleapis.com'||u.hostname.endsWith('.storage.googleapis.com')||u.hostname.endsWith('.mux.com')||u.hostname.endsWith('.amazonaws.com')))
 throw unavailable();return u.toString();}catch{throw unavailable();}
}

export function createMuxTestClient({tokenId,tokenSecret,origin,fetcher=fetch,testAsset=true}={}){
 if(!ID.test(tokenId??'')||typeof tokenSecret!=='string'||tokenSecret.length<8||tokenSecret.length>512||
 tokenSecret.includes('\n')||!validOrigin(origin))throw unavailable();
 const headers={authorization:'Basic '+Buffer.from(tokenId+':'+tokenSecret).toString('base64'),'content-type':'application/json'};
 async function call(path,body){
  const r=await fetcher(new URL('/video/v1/'+path,'https://api.mux.com'),{method:body?'POST':'GET',headers,
   ...(body?{body:JSON.stringify(body)}:{}),redirect:'error',cache:'no-store',signal:AbortSignal.timeout(10000)});
  if(!r.ok)throw unavailable();
  const data=JSON.parse(await readBoundedGatewayResponse(r,262144,unavailable))?.data;
  if(!data||typeof data!=='object'||Array.isArray(data))throw unavailable();return data;
 }
 return {
  testAsset,
  create:reservation=>{if(!UUID.test(reservation))throw unavailable();return call('uploads',{cors_origin:origin,timeout:900,test:testAsset,
   new_asset_settings:{test:testAsset,playback_policies:['signed'],video_quality:'basic',passthrough:reservation,master_access:'none'}});},
  getUpload:id=>{if(!ID.test(id))throw unavailable();return call('uploads/'+id);},
  getAsset:id=>{if(!ID.test(id))throw unavailable();return call('assets/'+id);}
 };
}

const modeMatches=(value,testAsset)=>testAsset?value===true:value===false||value===undefined;
export function validUpload(data,reservation,uploadId,testAsset=true){
 const settings=data?.new_asset_settings;
 return ID.test(data?.id??'')&&(!uploadId||data.id===uploadId)&&settings?.passthrough===reservation&&
 Array.isArray(settings.playback_policies)&&settings.playback_policies.length===1&&settings.playback_policies[0]==='signed'&&
 modeMatches(data.test,testAsset)&&(testAsset?settings.test!==false:modeMatches(settings.test,false));
}

export function assetSnapshot(asset,reservation,uploadId,assetId,testAsset=true){
 if(asset?.id!==assetId||asset.passthrough!==reservation||asset.upload_id!==uploadId||!modeMatches(asset.test,testAsset)||
 (Array.isArray(asset.playback_ids)&&asset.playback_ids.some(p=>p?.policy!=='signed')))
 return {state:'unsafe',assetId,playbackId:null};
 if(asset.status==='errored')return {state:'errored',assetId,playbackId:null};
 if(asset.status==='preparing')return {state:'processing',assetId,playbackId:null};
 if(asset.status==='ready'&&asset.playback_ids?.length===1&&ID.test(asset.playback_ids[0]?.id??''))
  return {state:'ready',assetId,playbackId:asset.playback_ids[0].id};
 return {state:'unsafe',assetId,playbackId:null};
}
