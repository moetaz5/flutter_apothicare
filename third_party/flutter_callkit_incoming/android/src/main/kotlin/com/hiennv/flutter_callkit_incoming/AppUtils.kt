package com.hiennv.flutter_callkit_incoming

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;

object AppUtils {
    fun getAppIntent(context: Context, action: String? = null, data: Bundle? = null): Intent? {
        val intent = context.packageManager.getLaunchIntentForPackage(context.packageName)?.cloneFilter()
        // Never use FLAG_ACTIVITY_CLEAR_TOP or RESET_TASK_IF_NEEDED here: when MainActivity
        // is already alive, clearing top would recreate it and restart the Flutter app on answer.
        intent?.flags = Intent.FLAG_ACTIVITY_NEW_TASK or
            Intent.FLAG_ACTIVITY_SINGLE_TOP or
            Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
        intent?.putExtra(FlutterCallkitIncomingPlugin.EXTRA_CALLKIT_CALL_DATA, data)
        intent?.action = action
        return intent
    }

    fun createCircleDrawable(fillColor: Int): GradientDrawable {
        val shape: GradientDrawable = GradientDrawable()
        shape.setShape(GradientDrawable.OVAL)
        shape.setColor(fillColor)
        return shape
    }
}