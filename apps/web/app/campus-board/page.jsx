import Link from 'next/link';
import {campusBoardEnabled} from '../../../../packages/hosted-core/src/campus-board-api.mjs';
import CampusBoardWorkspace from '../CampusBoardWorkspace.jsx';
export const dynamic='force-dynamic';
export const metadata={title:'Campus marketplace and events | Student Creators'};
export default function CampusBoard(){
 if(!campusBoardEnabled(process.env))return <main id="main" className="main"><h1>Campus marketplace and events</h1><p role="status">The campus board is not available yet.</p><Link href="/communities">Back to communities</Link></main>;
 return <CampusBoardWorkspace/>;
}
