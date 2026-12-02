export function readMediaMode(env=process.env){
 const mode=env.STUDENT_CREATORS_MEDIA_MODE;
 if(mode===undefined)return env.STUDENT_CREATORS_ENVIRONMENT==='production'?'private':'test';
 if(!['private','test','disabled'].includes(mode))throw Error('INVALID_MEDIA_MODE');
 return mode;
}
