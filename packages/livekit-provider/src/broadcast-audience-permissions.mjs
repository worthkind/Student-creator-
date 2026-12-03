// Audience permissions never include camera, screen audio, data or metadata.
// LiveKit protobuf TrackSource enum: MICROPHONE=2, SCREEN_SHARE=3.
export const audienceModes=Object.freeze(['listen','speak','share','speak_share']);
export function audienceSources(mode){
 if(!audienceModes.includes(mode))throw Error('INVALID_AUDIENCE_MODE');
 return [...(mode==='speak'||mode==='speak_share'?['MICROPHONE']:[]),...(mode==='share'||mode==='speak_share'?['SCREEN_SHARE']:[])];
}
export function audiencePermissionMatches(permission,mode){
 if(!permission||typeof permission!=='object'||Array.isArray(permission)||permission.canSubscribe!==true||![undefined,false].includes(permission.canPublishData)||![undefined,false].includes(permission.canUpdateMetadata))return false;
 const expected=audienceSources(mode);
 if(!expected.length)return permission.canPublish===false||permission.canPublish===undefined;
 if(permission.canPublish!==true||!Array.isArray(permission.canPublishSources))return false;
 const sources=permission.canPublishSources.map(s=>s===2?'MICROPHONE':s===3?'SCREEN_SHARE':s);
 return sources.length===expected.length&&new Set(sources).size===sources.length&&expected.every(s=>sources.includes(s));
}

// Safe for browser use: only a provider-confirmed restricted audience mode can
// enable explicit user capture controls. Unknown or broader grants fail closed.
export function audienceModeOf(permission){return audienceModes.find(m=>audiencePermissionMatches(permission,m))??'unconfirmed';}
export function audienceCaptureControls(permission){const mode=audienceModeOf(permission);return {microphone:mode==='speak'||mode==='speak_share',screen:mode==='share'||mode==='speak_share'};}
