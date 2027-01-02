package com.proxyan.client

import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.text.Editable
import android.text.InputType
import android.text.TextWatcher
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.EditText
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.appcompat.widget.SwitchCompat

object AppColors {
    var BG_DARK = 0xFF0B1324.toInt()
    var CARD_DARK = 0xFF111C33.toInt()
    const val PILL_DARK = 0xFF182640.toInt()
    const val BORDER_DARK = 0xFF243554.toInt()
    const val CYAN = 0xFF38BDF8.toInt()
    const val EMERALD = 0xFF10B981.toInt()
    const val BLUE = 0xFF2563EB.toInt()
    const val TEXT_MAIN = 0xFFFFFFFF.toInt()
    const val TEXT_SUB = 0xFF94A3B8.toInt()
    const val TEXT_DIM = 0xFF64748B.toInt()
    const val RED = 0xFFEF4444.toInt()
    const val AMBER = 0xFFF59E0B.toInt()

    fun applyTheme(mode: AppThemeMode) {
        if (mode == AppThemeMode.AMOLED) {
            BG_DARK = 0xFF000000.toInt()
            CARD_DARK = 0xFF0B0D12.toInt()
        } else {
            BG_DARK = 0xFF0B1324.toInt()
            CARD_DARK = 0xFF111C33.toInt()
        }
    }
}

object Ui {
    fun dp(ctx: Context, v: Int): Int = (v * ctx.resources.displayMetrics.density).toInt()

    fun roundedBg(ctx: Context, color: Int, radiusDp: Int, strokeColor: Int? = null, strokeDp: Int = 1): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            setColor(color)
            cornerRadius = dp(ctx, radiusDp).toFloat()
            if (strokeColor != null) setStroke(dp(ctx, strokeDp), strokeColor)
        }
    }

    fun text(
        ctx: Context,
        value: String,
        sizeSp: Float = 13f,
        color: Int = AppColors.TEXT_MAIN,
        bold: Boolean = false,
        mono: Boolean = false
    ): TextView {
        return TextView(ctx).apply {
            text = value
            setTextColor(color)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, sizeSp)
            if (bold) setTypeface(Typeface.DEFAULT, Typeface.BOLD)
            if (mono) typeface = Typeface.MONOSPACE
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        }
    }

    fun sectionTitle(ctx: Context, value: String, color: Int = AppColors.CYAN): TextView {
        return text(ctx, value, 11f, color, bold = true)
    }

    fun card(ctx: Context, paddingDp: Int = 14): LinearLayout {
        return LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(ctx, paddingDp), dp(ctx, paddingDp), dp(ctx, paddingDp), dp(ctx, paddingDp))
            background = roundedBg(ctx, AppColors.CARD_DARK, 14, AppColors.BORDER_DARK, 1)
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply { topMargin = dp(ctx, 12) }
        }
    }

    fun tabScroll(ctx: Context): Pair<ScrollView, LinearLayout> {
        val scroll = ScrollView(ctx).apply {
            isFillViewport = true
            setBackgroundColor(AppColors.BG_DARK)
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        }
        val container = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(ctx, 14), dp(ctx, 12), dp(ctx, 14), dp(ctx, 24))
        }
        scroll.addView(container)
        return scroll to container
    }

    fun actionButton(
        ctx: Context,
        label: String,
        bgColor: Int = AppColors.BLUE,
        textColor: Int = AppColors.TEXT_MAIN,
        heightDp: Int = 38,
        textSizeSp: Float = 12f,
        radiusDp: Int = 9,
        onClick: () -> Unit
    ): TextView {
        return TextView(ctx).apply {
            text = label
            gravity = Gravity.CENTER
            setTextColor(textColor)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, textSizeSp)
            setTypeface(Typeface.DEFAULT, Typeface.BOLD)
            background = roundedBg(ctx, bgColor, radiusDp)
            setPadding(dp(ctx, 8), 0, dp(ctx, 8), 0)
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                dp(ctx, heightDp)
            )
            isClickable = true
            isFocusable = true
            setOnClickListener { onClick() }
        }
    }

    fun smallButton(
        ctx: Context,
        label: String,
        bgColor: Int = AppColors.PILL_DARK,
        textColor: Int = AppColors.TEXT_MAIN,
        heightDp: Int = 32,
        onClick: () -> Unit
    ): TextView {
        return TextView(ctx).apply {
            text = label
            gravity = Gravity.CENTER
            setTextColor(textColor)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            setTypeface(Typeface.DEFAULT, Typeface.BOLD)
            background = roundedBg(ctx, bgColor, 8)
            setPadding(dp(ctx, 10), 0, dp(ctx, 10), 0)
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                dp(ctx, heightDp)
            )
            isClickable = true
            setOnClickListener { onClick() }
        }
    }

    fun chip(
        ctx: Context,
        label: String,
        active: Boolean,
        activeColor: Int = AppColors.BLUE,
        onClick: () -> Unit
    ): TextView {
        return TextView(ctx).apply {
            text = label
            gravity = Gravity.CENTER
            setTextColor(AppColors.TEXT_MAIN)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            setTypeface(Typeface.DEFAULT, Typeface.BOLD)
            background = roundedBg(ctx, if (active) activeColor else AppColors.PILL_DARK, 7)
            setPadding(dp(ctx, 10), dp(ctx, 6), dp(ctx, 10), dp(ctx, 6))
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply { rightMargin = dp(ctx, 6) }
            isClickable = true
            setOnClickListener { onClick() }
        }
    }

    fun horizontalChips(ctx: Context, views: List<View>): HorizontalScrollView {
        val hScroll = HorizontalScrollView(ctx).apply {
            isHorizontalScrollBarEnabled = false
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        }
        val row = LinearLayout(ctx).apply { orientation = LinearLayout.HORIZONTAL }
        views.forEach { row.addView(it) }
        hScroll.addView(row)
        return hScroll
    }

    fun toggleRow(
        ctx: Context,
        title: String,
        subtitle: String? = null,
        checked: Boolean,
        onChange: (Boolean) -> Unit
    ): LinearLayout {
        val row = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        }
        val col = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        col.addView(text(ctx, title, 14f, AppColors.TEXT_MAIN, bold = true))
        if (!subtitle.isNullOrEmpty()) {
            col.addView(text(ctx, subtitle, 11f, AppColors.TEXT_SUB).apply {
                setPadding(0, dp(ctx, 2), dp(ctx, 6), 0)
            })
        }
        val sw = SwitchCompat(ctx).apply {
            isChecked = checked
            thumbTintList = ColorStateList.valueOf(AppColors.CYAN)
            trackTintList = ColorStateList.valueOf(if (checked) AppColors.EMERALD else AppColors.BORDER_DARK)
            setOnCheckedChangeListener { _, isChecked ->
                trackTintList = ColorStateList.valueOf(if (isChecked) AppColors.EMERALD else AppColors.BORDER_DARK)
                onChange(isChecked)
            }
        }
        row.addView(col)
        row.addView(sw)
        return row
    }

    fun editText(
        ctx: Context,
        value: String,
        hint: String,
        inputType: Int = InputType.TYPE_CLASS_TEXT,
        onChange: ((String) -> Unit)? = null
    ): EditText {
        return EditText(ctx).apply {
            setText(value)
            this.hint = hint
            setHintTextColor(AppColors.TEXT_DIM)
            setTextColor(AppColors.TEXT_MAIN)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            val isMultiLine = (inputType and InputType.TYPE_TEXT_FLAG_MULTI_LINE) != 0
            setSingleLine(!isMultiLine)
            this.inputType = inputType
            if (isMultiLine) minLines = 3
            background = roundedBg(ctx, AppColors.PILL_DARK, 8, AppColors.BORDER_DARK, 1)
            setPadding(dp(ctx, 10), dp(ctx, 9), dp(ctx, 10), dp(ctx, 9))
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
            if (onChange != null) {
                addTextChangedListener(object : TextWatcher {
                    override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
                    override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
                    override fun afterTextChanged(s: Editable?) {
                        onChange(s?.toString() ?: "")
                    }
                })
            }
        }
    }

    fun divider(ctx: Context): View {
        return View(ctx).apply {
            setBackgroundColor(AppColors.BORDER_DARK)
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                dp(ctx, 1)
            ).apply {
                topMargin = dp(ctx, 8)
                bottomMargin = dp(ctx, 8)
            }
        }
    }

    fun hRow(ctx: Context, spacingDp: Int = 8): LinearLayout {
        return LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        }
    }

    fun addRowItem(row: LinearLayout, view: View, weight: Float = 1f, leftMarginDp: Int = 0) {
        val prevHeight = (view.layoutParams as? LinearLayout.LayoutParams)?.height ?: ViewGroup.LayoutParams.WRAP_CONTENT
        view.layoutParams = LinearLayout.LayoutParams(
            0,
            if (prevHeight > 0) prevHeight else ViewGroup.LayoutParams.WRAP_CONTENT,
            weight
        ).apply {
            leftMargin = dp(row.context, leftMarginDp)
        }
        row.addView(view)
    }

    fun setMargins(view: View, leftDp: Int, topDp: Int, rightDp: Int, bottomDp: Int) {
        val lp = view.layoutParams as? ViewGroup.MarginLayoutParams
        if (lp != null) {
            val d = view.context.resources.displayMetrics.density
            lp.setMargins((leftDp * d).toInt(), (topDp * d).toInt(), (rightDp * d).toInt(), (bottomDp * d).toInt())
            view.layoutParams = lp
        }
    }
}
