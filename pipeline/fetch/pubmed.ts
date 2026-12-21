import { join } from "node:path";

const root = "https://eutils.ncbi.nlm.nih.gov/entrez/eutils/";
const term = '("JAMA"[Journal] OR "JAMA Surg"[Journal] OR "J Bone Joint Surg Am"[Journal] OR "J Arthroplasty"[Journal] OR "Ann Surg"[Journal] OR "JAMA Netw Open"[Journal]) AND 2025[Date - Publication] AND hasabstract';
const search = await fetch(root + "esearch.fcgi?db=pubmed&retmode=json&retmax=9999&term=" + encodeURIComponent(term));
const { idlist } = (await search.json()).esearchresult;
const authors = [];
for (let i = 0; i < idlist.length; i += 100) {
  await Bun.sleep(500);
  const ids = idlist.slice(i, i + 100);
  const response = await fetch(root + "efetch.fcgi?db=pubmed&retmode=xml&id=" + ids.join(","));
  const articles = (await response.text()).match(/<PubmedArticle>[\s\S]*?<\/PubmedArticle>/g) ?? [];
  if (articles.length !== ids.length) throw new Error("Incomplete PubMed batch " + i);
  for (const article of articles) {
    const pmid = article.match(/<PMID[^>]*>(\d+)<\/PMID>/)?.[1];
    const journal = article.match(/<MedlineTA>([^<]+)<\/MedlineTA>/)?.[1];
    const list = article.match(/<AuthorList[^>]*>([\s\S]*?)<\/AuthorList>/)?.[1] ?? "";
    for (const author of list.match(/<Author\b[^>]*>[\s\S]*?<\/Author>/g) ?? []) {
      const first = author.match(/<ForeName>([^< ]+)/)?.[1];
      const last = author.match(/<LastName>([^<]+)/)?.[1];
      for (const m of author.matchAll(/<Affiliation>([^<]+)/g)) {
        if (first && last && pmid && journal) authors.push({ pmid, journal, first, last, affiliation: m[1].split("@")[0] });
      }
    }
  }
}
await Bun.write(join(process.env.PIPELINE_DATA_DIR ?? ".data", "raw/pubmed_authors.json"), JSON.stringify(authors));
