import Link from 'next/link';
import {studentGroupsEnabled} from '../../../../../packages/hosted-core/src/student-groups-api.mjs';
import StudentGroupsWorkspace from '../../StudentGroupsWorkspace.jsx';
export const dynamic='force-dynamic';
export const metadata={title:'Student groups | Student Creators'};
export default function StudentGroups(){
 if(!studentGroupsEnabled(process.env))return <main id="main" className="main"><h1>Student groups</h1><p role="status">Student groups are not currently available.</p><Link href="/communities">Back to communities</Link></main>;
 return <StudentGroupsWorkspace/>;
}
