import * as admin from "firebase-admin";
import * as functions from "firebase-functions/v2";
import axios from "axios";

admin.initializeApp();

const API_BASE = "https://sabbath-school.adventech.io/api/v2";
const TOPIC = "all_users";
const STATE_COLLECTION = "notification_state";
const STATE_DOC = "weekly_lesson";

interface Quarterly {
  id: string;
  title: string;
}

interface Lesson {
  id: string;
  title: string;
  startDate: string;
  endDate: string;
}

interface NotificationState {
  lastNotifiedLessonIndex: string;
  lastNotifiedQuarterlyId: string;
  updatedAt: admin.firestore.Timestamp;
}

function isPrimaryQuarterly(id: string): boolean {
  return /^\d{4}-\d{2}$/.test(id.replace("quarterlies/", "").split("/").pop() || "");
}

function findCurrentLesson(lessons: Lesson[], now: Date): Lesson | null {
  const pad = (n: number) => n.toString().padStart(2, "0");
  const dateStr = `${pad(now.getDate())}/${pad(now.getMonth() + 1)}/${now.getFullYear()}`;

  for (const lesson of lessons) {
    const [sd, sm, sy] = lesson.startDate.split("/").map(Number);
    const [ed, em, ey] = lesson.endDate.split("/").map(Number);
    const start = new Date(sy, sm - 1, sd);
    const end = new Date(ey, em - 1, ed);
    if (now >= start && now <= end) return lesson;
  }
  return null;
}

export const checkNewWeeklyLesson = functions.scheduler.onSchedule(
  {
    schedule: "0 18 * * 6",
    timeZone: "UTC",
  },
  async (event) => {
    const now = new Date();

    // 1. Fetch English quarterlies
    const qResp = await axios.get<{ quarterlies: Quarterly[] }>(
      `${API_BASE}/en/quarterlies/index.json`
    );
    const quarterlies = (qResp.data.quarterlies || qResp.data).filter((q: any) =>
      isPrimaryQuarterly(typeof q === "string" ? q : q.id)
    ) as Quarterly[];

    if (quarterlies.length === 0) {
      functions.logger.warn("No primary quarterly found");
      return;
    }

    // 2. Use the first (most recent) primary quarterly
    const quarterly = quarterlies.sort((a, b) => b.id.localeCompare(a.id))[0];
    const qid = quarterly.id.replace("quarterlies/", "").trim();

    // 3. Fetch its lessons
    const lResp = await axios.get<{ lessons: Lesson[] }>(
      `${API_BASE}/en/quarterlies/${qid}/index.json`
    );
    const lessons = (lResp.data.lessons || lResp.data) as Lesson[];

    // 4. Find current week's lesson
    const currentLesson = findCurrentLesson(lessons, now);
    if (!currentLesson) {
      functions.logger.warn("No lesson found for current date");
      return;
    }

    const lessonId = currentLesson.id.split("/").pop() || currentLesson.id;

    // 5. Check against last notified state
    const stateRef = admin
      .firestore()
      .collection(STATE_COLLECTION)
      .doc(STATE_DOC);
    const stateSnap = await stateRef.get();
    const state = stateSnap.data() as NotificationState | undefined;

    if (
      state &&
      state.lastNotifiedQuarterlyId === qid &&
      state.lastNotifiedLessonIndex === lessonId
    ) {
      functions.logger.info(
        `Lesson ${lessonId} already notified for quarterly ${qid}`
      );
      return;
    }

    // 6. Send FCM to all_users topic
    const message: admin.messaging.Message = {
      topic: TOPIC,
      notification: {
        title: "New Lesson Available",
        body: `This week's lesson is ready: '${currentLesson.title}' — swipe to preview.`,
      },
      data: {
        payload: `open_lesson|${lessonId}|${encodeURIComponent(currentLesson.title)}`,
      },
    };

    await admin.messaging().send(message);
    functions.logger.info(
      `Sent new lesson notification: ${currentLesson.title} (${lessonId})`
    );

    // 7. Update state
    await stateRef.set({
      lastNotifiedLessonIndex: lessonId,
      lastNotifiedQuarterlyId: qid,
      updatedAt: admin.firestore.Timestamp.now(),
    });
  }
);
