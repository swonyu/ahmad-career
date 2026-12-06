import type { PageProps } from "../request-context";
import { serverI18n } from "../i18n/server";
import SiteFrame from "../components/SiteFrame";
import { ANDROID_PREVIEW_URL, IPHONE_APP_STORE_URL } from "../install-links";

export const metadata = { title: "Help and support" };

export default function SupportPage({ context }: PageProps) {
  const { t } = serverI18n(context);
  return <SiteFrame active="support" narrow>
    <section className="intro compact"><p className="eyebrow">{t("HELP AND SUPPORT")}</p><h1>{t("Help and")}<br /><em>{t("support")}</em></h1><p className="lede">{t("Find Saudi jobs from your CV on iPhone, or save a job link to follow up later.")}</p></section>
    <nav className="help-topics" aria-label={t("Help topics")}><a href="#getting-started">{t("Get started")}</a><a href="#connection">{t("Sign in")}</a><a href="#linkedin">{t("LinkedIn")}</a><a href="#applications">{t("Applications")}</a><a href="#your-data">{t("Your data")}</a><a href="#troubleshooting">{t("Get help")}</a></nav>
    <section className="card prose" id="getting-started">
      <h2>{t("Get started in three steps")}</h2>
      <p><a href="/phone">{t("Open Career Finder")}</a> {t("in your phone browser. Its five sections are Search, Saved, Apply, Profile and Settings.")}</p>
      <ol><li><strong>{t("Find a job.")}</strong> {t(" On iPhone, choose Find jobs from my CV on Start and select your CV. You can also find a job on an external site and save its link in Career Finder.")}</li><li><strong>{t("Prepare your profile.")}</strong> {t(" Add your contact details and choose your PDF CV. Review your information before saving it online.")}</li><li><strong>{t("Choose how to apply.")}</strong> {t(" Open the original posting and apply on its website.")}</li></ol>
      <details><summary>{t("How does job search work?")}</summary><p>{t("When the Headcount Labs feed is available, the iPhone app uses job titles from your CV to look for recent listings in Saudi Arabia. Coverage is limited to this feed. Open the original posting to check the employer, the requirements, and whether the job is still open.")}</p><p>{t("In-app employer-board search is currently unavailable. In the web app, open Search on LinkedIn or choose Add job link to save a posting you found elsewhere.")}</p></details>
      <details><summary>{t("How do I keep track after applying?")}</summary><p>{t("Open a job in Saved and choose Edit application record. Add a stage, applied date, follow-up date, or private note. The Follow-ups filter lists open records in date order. These details stay on the phone and do not create an employer-confirmed receipt.")}</p><p>{t("Removing a bookmark keeps its application record. Closing an application keeps the applied mark. To correct that mark, choose Saved for later in the record and confirm Mark not applied. This does not withdraw the application you sent to the employer.")}</p></details>
      <details><summary>{t("Can I add the web app to my home screen?")}</summary><p>{t("On iPhone, open Career Finder in Safari, tap Share, then Add to Home Screen. On Android, open the browser menu and choose Add to Home screen or Install app if offered. An internet connection is needed to open this web app and confirm an account. Clearing browser data can remove its local drafts.")}</p></details>
    </section>
    <section className="card prose" id="connection">
      <h2>{t("Sign in and connect your phone")}</h2>
      <p><strong>{t("Using the web app?")}</strong> {t(" Choose Sign in from the header or Settings, then create your private workspace from Profile. You do not need a connection code. Save on this phone keeps a draft locally; Save profile online uploads the details and CV you selected.")}</p>
      <p><strong>{t("Using the native iPhone or Android app?")}</strong> {t(" Follow these connection steps:")}</p>
      <p><a href={IPHONE_APP_STORE_URL} target="_blank" rel="noopener noreferrer">{t("Get the iPhone app")}</a> · <a href={ANDROID_PREVIEW_URL} target="_blank" rel="noopener noreferrer">{t("Get the Android preview")}</a></p>
      <ol><li>{t("Open ")}<a href="/connect">{t("Connect")}</a>{t(" and choose an available sign-in method: Google, LinkedIn, or ChatGPT. A method becomes available only after its provider setup is complete.")}</li><li>{t("Create a connection code. Open the connection settings in the phone app and enter the code.")}</li><li>{t("Review your phone draft, then choose what to save online. Connecting alone does not upload your CV.")}</li></ol>
      <p>{t("A code works once and expires after five minutes. Use the same account when you connect another phone to recover your saved information.")}</p>
      <details><summary>{t("Can I sign in with Google or LinkedIn?")}</summary><p>{t("When enabled, the Google and LinkedIn buttons sign you into Career Finder directly through that provider. ChatGPT remains a separate sign-in option and may also offer Google on its own sign-in screen. To keep the same workspace, use your original sign-in method or sign in first and connect another method from Account. Matching email addresses never merge accounts automatically. Career Finder does not receive your provider passwords.")}</p><p>{t("LinkedIn can sign you in even if it supplies no verified email. You can pair a phone and use your workspace.")}</p></details>
      <details><summary>{t("My code expired or my phone is lost")}</summary><p>{t("Generate a new code if the old one expired. For a lost phone, open ")}<a href="/account">{t("Account")}</a> {t(" and disconnect it, then connect your replacement. Disconnecting stops future account access; it cannot erase files already on a device.")}</p></details>
    </section>
    <section className="card prose" id="linkedin">
      <h2>{t("Use your LinkedIn profile")}</h2>
      <p>{t("Add your personal LinkedIn profile URL in the phone app’s profile form. It is optional and separate from your portfolio. The app removes tracking information from the link.")}</p><p>{t("Choose ")}<strong>{t("Search LinkedIn")}</strong> {t(" to open LinkedIn’s jobs page. Finish any LinkedIn sign-in or application on LinkedIn.")}</p>
      <details><summary>{t("What does saving a LinkedIn link do?")}</summary><p>{t("It saves the profile link you provide. It does not connect or verify your LinkedIn account, import your employment history, or allow Career Finder to apply through LinkedIn. You will see the exact link in an application review before an authorized employer integration can receive it.")}</p></details>
      <details><summary>{t("Can I change or remove the link?")}</summary><p>{t("Yes. Edit or clear the LinkedIn field and save your profile. Prepare a new application review after any change. Earlier application records keep the information you approved at the time.")}</p></details>
    </section>
    <section className="card prose" id="applications">
      <h2>{t("Apply and track your progress")}</h2>
      <p>{t("Open the original job posting, check the details, and apply on that site. If you want to follow up, save the job link in Career Finder and update its application record after you apply. That record is your own note about the application.")}</p>
    </section>
    <section className="card prose" id="your-data">
      <h2>{t("Keep control of your data")}</h2>
      <p>{t("Open ")}<a href="/account">{t("Account")}</a> {t(" to download your records or CVs, disconnect phones, or delete your cloud workspace. Read the ")}<a href="/privacy">{t("privacy notice")}</a> {t(" for details.")}</p>
      <details><summary>{t("My CV upload stopped")}</summary><p>{t("Keep your PDF on your phone. After one minute, open Account and choose Recover interrupted uploads. A recovered file stays private. Save the profile from your phone to attach it, or upload the original PDF again if asked.")}</p></details>
      <details><summary>{t("Another phone changed my profile")}</summary><p>{t("Review both versions in the phone app before choosing which to keep. Your unsaved phone draft stays available.")}</p></details>
      <details><summary>{t("Another browser tab changed my phone draft")}</summary><p>{t("The web app keeps the newer saved version and asks you to reload. Keep the current page open if it contains unsaved edits. Export a recovery copy before resetting damaged or unfamiliar saved data. A different account or a newly created workspace never silently adopts an earlier account’s draft.")}</p></details>
      <details><summary>{t("What happens when I delete my workspace?")}</summary><p>{t("The service removes active account records and CV files. It cannot recall applications sent to employers or erase local files on a phone. Deletion also removes duplicate-prevention history, so keep your export and check earlier applications before starting again.")}</p></details>
      <details><summary>{t("What are the preview limits?")}</summary><p>{t("A workspace can keep five PDFs within 25 MiB, 200 opportunities, 100 application reviews, 500 application records, and ten phone connections. Each PDF can be up to 5 MiB. The service currently allows up to 250 workspaces and has shared storage and application limits. A capacity message preserves existing records and does not start a paid upgrade. Choose English, Arabic, or your device language in Settings. Arabic uses a right-to-left layout. Job postings, names, CVs, and text you write stay in their original language.")}</p></details>
    </section>
    <section className="card prose" id="troubleshooting">
      <h2>{t("Still need help?")}</h2><p>{t("Report a reproducible technical problem in the project’s public issue tracker. Include your phone model, OS and app versions, and the steps that caused the problem.")}</p><p><strong>{t("Keep private information out of public issues.")}</strong> {t(" Do not attach your CV, email address, connection code, session token, or an unredacted account export. This is a development preview; a response time is not guaranteed.")}</p>
      <a className="button secondary" href="https://github.com/swonyu/ahmad-career/issues" target="_blank" rel="noopener noreferrer">{t("Report a problem")}</a>
    </section>
  </SiteFrame>;
}
