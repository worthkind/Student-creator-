export function generalMediaEnabled(env={}) {
  return env.STUDENT_CREATORS_GENERAL_MEDIA_ENABLED==='true'&&env.STUDENT_CREATORS_GENERAL_MEDIA_SCHEMA_READY==='true';
}
