import {createAccountOnboardingHandler} from '../../../../lib/hosted-account-onboarding.mjs';
export const runtime='nodejs';
export const dynamic='force-dynamic';
export async function POST(request){return createAccountOnboardingHandler()(request);}
