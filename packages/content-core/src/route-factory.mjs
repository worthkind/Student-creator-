import {readDedicatedSupabaseRuntimeConfig} from './supabase-runtime-config.mjs';
import {createDraftHandler} from './draft-api.mjs';
import {generalMediaEnabled} from './general-media-runtime.mjs';
import {createSupabaseDraftDependencies} from './supabase-draft-store.mjs';
import {createCatalogHandler,createSupabaseCatalogStore} from './catalog-api.mjs';
import {createModerationHandler,createSupabaseModerationDependencies} from './moderation-api.mjs';
import {createReviewSubmissionHandler,createSupabaseSubmissionDependencies} from './submission-api.mjs';

const outage=()=>Response.json({error:'SERVICE_NOT_CONFIGURED'},{status:503,headers:{'cache-control':'no-store'}});
const unavailable=()=>Response.json({error:'SERVICE_UNAVAILABLE'},{status:503,headers:{'cache-control':'no-store'}});
/** Lazily bind server configuration so builds never require production secrets. */
export function buildDraftRoute({getEnv=()=>process.env,fetcher=fetch,audit,authFactory}={}){
  return async request=>{
    try{
      const config=readDedicatedSupabaseRuntimeConfig(getEnv(),{server:true});
      if(!config)return outage();
      if(typeof authFactory!=='function')return unavailable();
      const {auth,store}=createSupabaseDraftDependencies({url:config.url,publicKey:config.publishableKey,serverKey:config.serverKey,fetcher,authFactory});
      return await createDraftHandler({auth,store,audit,allowGeneral:generalMediaEnabled(getEnv())})(request);
    }catch{return Response.json({error:'SERVICE_UNAVAILABLE'},{status:503,headers:{'cache-control':'no-store'}});}
  };
}
/** Catalog uses only the public publishable key; never requests the service key. */
export function buildCatalogRoute({getEnv=()=>process.env,fetcher=fetch}={}){
  return async request=>{
    try{
      const config=readDedicatedSupabaseRuntimeConfig(getEnv());
      if(!config)return outage();
      const store=createSupabaseCatalogStore({url:config.url,publicKey:config.publishableKey,fetcher});
      return await createCatalogHandler({store})(request);
    }catch{return Response.json({error:'SERVICE_UNAVAILABLE'},{status:503,headers:{'cache-control':'no-store'}});}
  };
}

/** Only authenticated, active staff may review an in-review lesson. */
export function buildModerationRoute({getEnv=()=>process.env,fetcher=fetch,audit,authFactory}={}){
  return async (request,{lessonId}={})=>{
    try {
      const config=readDedicatedSupabaseRuntimeConfig(getEnv(),{server:true});
      if(!config)return outage();
      if(typeof authFactory!=='function')return unavailable();
      const {auth,store}=createSupabaseModerationDependencies({url:config.url,publicKey:config.publishableKey,serverKey:config.serverKey,fetcher,authFactory});
      return await createModerationHandler({auth,store,audit})(request,{lessonId});
    }catch{return Response.json({error:'SERVICE_UNAVAILABLE'},{status:503,headers:{'cache-control':'no-store'}});}
  };
}

/** Only a verified, unsuspended creator can submit a private ready lesson for review. */
export function buildReviewSubmissionRoute({getEnv=()=>process.env,fetcher=fetch,audit,authFactory}={}){
 return async (request,{lessonId}={})=>{
  try{
    const config=readDedicatedSupabaseRuntimeConfig(getEnv(),{server:true});
    if(!config)return outage();
    if(typeof authFactory!=='function')return unavailable();
    const {auth,store}=createSupabaseSubmissionDependencies({url:config.url,publicKey:config.publishableKey,serverKey:config.serverKey,fetcher,authFactory});
    return await createReviewSubmissionHandler({auth,store,audit})(request,{lessonId});}
  catch{return Response.json({error:'SERVICE_UNAVAILABLE'},{status:503,headers:{'cache-control':'no-store'}});}
 };
}
