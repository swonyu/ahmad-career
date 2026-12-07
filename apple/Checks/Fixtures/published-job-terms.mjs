import {publicGreenhouseTerms} from '../../../hosted/shared/published-job-terms.mjs';

const source = {id: 'greenhouse:card-fixture', name: 'Fictional Studio', provider: 'greenhouse',
  boardUrl: 'https://job-boards.greenhouse.io/card-fixture'};
const fields = [
  [{name: 'Employment type', value: 'Part-time'}, {name: 'Preferred experience', value: '3–5 years'}],
  [{name: 'نوع العقد', value: 'دوام كامل'}, {name: 'الحد الأدنى للخبرة', value: '٣ سنوات'}],
  [{name: 'Team experience', value: '8 years'}, {name: 'Employment type', value: 'Not yet specified'}]
];
const titles = ['Software Engineer, API', 'Software Engineer, Client', 'Software Engineer, Platform'];
const now = Date.now();
const jobs = fields.map((metadata, index) => ({
  id: source.id + ':' + (901 + index), sourceId: source.id, sourceName: source.name, provider: source.provider,
  title: titles[index], company: source.name, location: 'Riyadh, Saudi Arabia', country: null, remote: null,
  url: source.boardUrl + '/jobs/' + (901 + index), summary: '', ...publicGreenhouseTerms(metadata),
  publishedAt: new Date(now - (index + 1) * 86400000).toISOString(), checkedAt: new Date(now).toISOString(), stale: false
}));
const {publishedExperience: _duration, ...seniorityJob} = jobs[0];
jobs.push({...seniorityJob, id: source.id + ':904', title: 'Software Engineer, Operations',
  url: source.boardUrl + '/jobs/904', publishedEmploymentType: 'Contract',
  publishedSeniority: 'Mid to senior'});
console.log(JSON.stringify(jobs));
