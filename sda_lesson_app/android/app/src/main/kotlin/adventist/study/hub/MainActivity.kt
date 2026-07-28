package adventist.study.hub

import android.content.Context
import com.ryanheise.audioservice.AudioServiceActivity

class MainActivity : AudioServiceActivity() {
    override fun onDestroy() {
        if (isFinishing) {
            clearReaderResumeState()
        }
        super.onDestroy()
    }

    private fun clearReaderResumeState() {
        getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .edit()
            .remove("flutter.main_navigation_last_tab_index")
            .remove("flutter.app_resume_reader_lesson_index")
            .remove("flutter.app_resume_reader_lesson_title")
            .remove("flutter.app_resume_reader_scroll_offset")
            .remove("flutter.app_resume_reader_saved_at")
            .apply()
    }
}
