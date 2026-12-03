const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
export function validPublicMediaContext(row,{allowGeneral=false}={}) {
 if(!row||!UUID.test(row.institution_id??'')||row.institution?.active!==true||row.institution.id!==row.institution_id)return false;
 if(row.course_id===null)return allowGeneral&&row.course===null&&['video','short'].includes(row.content_format);
 return UUID.test(row.course_id??'')&&row.course?.active===true&&row.course.id===row.course_id&&row.course.institution_id===row.institution_id;
}
