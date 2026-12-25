package com.shahidy.iikb.keyboard

import android.content.Context
import android.util.Patterns
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathOperation
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.drawOutline
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalTextToolbar
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withLink
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import coil3.network.NetworkHeaders
import coil3.network.httpHeaders
import coil3.request.ImageRequest
import com.kyant.backdrop.backdrops.layerBackdrop
import com.kyant.backdrop.backdrops.rememberLayerBackdrop
import com.shahidy.iikb.Text
import com.shahidy.iikb.Tracking
import com.shahidy.iikb.app.glass
import kotlin.math.PI
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.roundToInt
import kotlinx.coroutines.withTimeoutOrNull

val LocalChats = staticCompositionLocalOf<Chats> { error("no chats") }
val LocalChatPhotos = staticCompositionLocalOf<ChatPhotos> { error("no photos") }

/**
 * The chats panel (docs/extensions.md), as iOS's `ChatPanel`: the open chat's messages, yours on the right, over the
 * message box the keys and the bar's mic type into. Opened from the menu it fills a keyboard grown for it, the chats as
 * tabs in the bar's row beside More, so you read and dictate with the keys down; a tap on the box brings the keys up
 * under it, the bar's suggestions on them, and a tap on the messages puts them away. The tabs and More stay where they
 * are as the keys come and go, on glass over the messages scrolling under them. With the keys down the bar's row is
 * left clear here but for them, so the bar's mic, drawn under it, shows and takes its taps.
 */
@Composable
fun ChatPanel(state: Overlay.State, line: Overlay.Line) {
    val look = LocalColors.current
    val chats = LocalChats.current
    val actions = LocalActions.current
    val bar = state.toolbar ?: return
    val keysUp = state.keysUp
    val empty = chats.messages.isEmpty()
    val quiet = when {
        !chats.listed -> "Loading chats…"
        chats.list.isEmpty() -> "No chats yet."
        chats.loaded && empty -> "No messages yet."
        else -> null
    }
    val backdrop = rememberLayerBackdrop()
    var photo by remember { mutableStateOf<Opened?>(null) }
    LaunchedEffect(chats.open) { photo = null }
    val row = bar.height.toFloat()
    val attached = LocalChatPhotos.current.attached
    Box(Modifier.fillMaxSize()) {
        BoxWithConstraints(
            Modifier.fillMaxSize().padding(top = if (keysUp) 0.dp else row.dp)
                .padding(
                    start = state.minX.dp, end = state.endInset.dp, top = if (keysUp) (row - 6).dp else 0.dp,
                    bottom = if (keysUp) 0.dp else 8.dp,
                ),
        ) {
            // As iOS's `PanelView`: the box leaves the messages 46 unless photos are attached while you pick more.
            val most = maxHeight - BOX_GAP.dp - if (state.picking && attached.isNotEmpty()) 0.dp else MESSAGES_LEAST.dp
            Column(Modifier.fillMaxSize()) {
                Box(
                    Modifier.weight(1f).fillMaxWidth()
                        .clickable(remember { MutableInteractionSource() }, indication = null) {
                            chats.again()
                            if (keysUp) actions.browse()
                        },
                ) {
                    Box(Modifier.fillMaxSize().layerBackdrop(backdrop)) {
                        if (empty) (chats.problem ?: quiet)?.let { Notice(it) }
                        else Thread(chats.messages.takeLast(SHOWN), chats.problem) { photo = it }
                    }
                    photo?.let { PhotoView(it) { photo = null } }
                }
                Spacer(Modifier.size(BOX_GAP.dp))
                MessageBox(
                    line, chats.open?.name?.let { "Message $it" } ?: "Message", caret = keysUp && !state.picking,
                    picking = state.picking, most, backdrop,
                )
            }
        }
        // More's glass starts where the keys and the messages do, and the tabs a key's gap after it, as iOS's.
        val top = (bar.top + (bar.bar - TABS_HEIGHT) / 2).toFloat()
        val tabsX = bar.keysMinX.toFloat() + TABS_HEIGHT + 6
        if (!keysUp || chats.list.isNotEmpty()) GlassMore(bar.keysMinX.toFloat(), top, bar.glyph.toFloat(), backdrop)
        if (chats.list.isNotEmpty()) {
            val recording = !keysUp && (state.mic == "LISTENING" || state.mic == "WRITING")
            val end = if (recording) bar.cancel.x - 8 else bar.maxX
            ChatTabs(
                chats.list.map { it.name }, chats.list.indexOf(chats.open).takeIf { it >= 0 }, state.fresh, backdrop,
                (end.toFloat() - tabsX).coerceAtLeast(0f).dp, actions::chat, Modifier.offset(tabsX.dp, top.dp),
            )
        }
    }
}

/** More beside the tabs, on a circle of the bar's glass (tinted toward the label) as tall as their capsule, at `x`, `y`: it closes the chat. */
@Composable
private fun GlassMore(x: Float, y: Float, glyph: Float, backdrop: com.kyant.backdrop.Backdrop) {
    val look = LocalColors.current
    val actions = LocalActions.current
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    Box(
        Modifier.offset(x.dp, y.dp)
            .size(TABS_HEIGHT.dp).glass(CircleShape, backdrop, look.dark, under = look.card).clip(CircleShape)
            .background(look.label.copy(alpha = if (look.dark) 0.12f else 0.08f))
            .clickable(interaction, indication = null, onClick = actions::more),
        contentAlignment = Alignment.Center,
    ) { Glyph("more", look.label.copy(alpha = if (pressed) 0.55f else 1f), glyph.dp) }
}

@Composable
private fun Notice(text: String) {
    Box(Modifier.fillMaxSize().padding(horizontal = 16.dp), contentAlignment = Alignment.Center) {
        Text(text, color = LocalColors.current.secondary, fontSize = 15.sp, textAlign = TextAlign.Center)
    }
}

/**
 * One bubble of a message, as iOS's `ChatThread` draws one: its photos as an album with its words under them, then its
 * other files, and its words in their own bubble when there are no photos. A message that didn't go is drawn in full
 * color, its last bubble `failed`.
 */
private sealed interface Item {
    val mine: Boolean
    val pending: Boolean
    val failed: Boolean

    data class Words(
        val text: String, override val mine: Boolean, override val pending: Boolean, override val failed: Boolean = false,
    ) : Item

    data class Album(
        val photos: List<Picture>, val text: String, override val mine: Boolean, override val pending: Boolean,
        override val failed: Boolean = false,
    ) : Item

    data class Document(
        val file: Chats.Message.File, override val mine: Boolean, override val pending: Boolean, override val failed: Boolean = false,
    ) : Item
}

/** A photo in a message, at the address its extension serves it. */
private data class Picture(val file: Chats.Message.File, val url: String)

private fun items(messages: List<Chats.Message>, url: (Chats.Message.File) -> String?) = messages.flatMap { message ->
    val files = message.files.orEmpty()
    val failed = message.failed == true
    val waiting = message.pending == true && !failed
    val photos = files.filter { it.isImage }.mapNotNull { file -> url(file)?.let { Picture(file, it) } }
    val shown = buildList<Item> {
        if (photos.isNotEmpty()) add(Item.Album(photos, message.text, message.mine, waiting))
        files.filterNot { it.isImage }.forEach { add(Item.Document(it, message.mine, waiting)) }
        if (photos.isEmpty() && (message.text.isNotEmpty() || files.isEmpty())) add(Item.Words(message.text, message.mine, waiting))
    }
    if (!failed) shown
    else shown.dropLast(1) + when (val last = shown.last()) {
        is Item.Words -> last.copy(failed = true)
        is Item.Album -> last.copy(failed = true)
        is Item.Document -> last.copy(failed = true)
    }
}

/** A photo opened large over the messages. */
private class Opened(val file: Chats.Message.File, val url: String, val request: ImageRequest, val width: Int, val height: Int)

/**
 * The messages as Messages lays them out, the newest at the bottom and kept there as they come: a turn's bubbles 2
 * apart and turns 10, fading out over a line and a bit as they scroll up under the tabs and over less into the box.
 */
@Composable
private fun Thread(messages: List<Chats.Message>, problem: String?, open: (Opened) -> Unit) {
    val look = LocalColors.current
    val chats = LocalChats.current
    val list = rememberLazyListState()
    val shown = remember(messages, chats.open) { items(messages) { chats.url(it) } }
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val widest = minOf((maxWidth - TAIL.dp * 2) * 0.75f, 520.dp)
        LazyColumn(
            Modifier.fillMaxSize().fadeEnds(),
            state = list, reverseLayout = true,
            contentPadding = PaddingValues(top = (TOP_FADE - 12).dp, bottom = 14.dp),
        ) {
            problem?.let {
                item {
                    Text(
                        it, color = look.secondary, fontSize = 13.sp, textAlign = TextAlign.Center,
                        modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                    )
                }
            }
            val newest = shown.asReversed()
            itemsIndexed(newest) { index, item ->
                val above = newest.getOrNull(index + 1)?.mine == item.mine
                val below = newest.getOrNull(index - 1)?.mine == item.mine
                val gap = if (index == newest.lastIndex) 0.dp else if (above) 2.dp else 10.dp
                Box(
                    Modifier.fillMaxWidth().padding(top = gap, start = TAIL.dp, end = TAIL.dp),
                    contentAlignment = if (item.mine) Alignment.CenterEnd else Alignment.CenterStart,
                ) {
                    Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(MARK_GAP.dp)) {
                        if (item.failed && item.mine) NotSent()
                        val shape = BubbleShape(item.mine, above, below, tail = !below)
                        when (item) {
                            is Item.Words -> Bubble(item, shape, widest)
                            is Item.Document -> FileBubble(item, shape, widest)
                            is Item.Album -> AlbumBubble(item, above, below, widest, open)
                        }
                        if (item.failed && !item.mine) NotSent()
                    }
                }
            }
        }
    }
}

/** The messages fade out over `TOP_FADE` at the top and `BOTTOM_FADE` at the bottom. */
private fun Modifier.fadeEnds() = graphicsLayer(compositingStrategy = CompositingStrategy.Offscreen).drawWithContent {
    drawContent()
    val top = (TOP_FADE.dp.toPx() / size.height).coerceAtMost(0.5f)
    val bottom = (BOTTOM_FADE.dp.toPx() / size.height).coerceAtMost(0.5f)
    drawRect(
        Brush.verticalGradient(0f to Color.Transparent, top to Color.Black, 1 - bottom to Color.Black, 1f to Color.Transparent),
        blendMode = BlendMode.DstIn,
    )
}

/**
 * A bubble's outline, as iOS's `UIBezierPath(bubble:)`: corners of 18, tightened to 6 on its side toward a neighbor
 * from the same side, as Messages'. With `tail`, the last of a run, its bottom corner on its side sweeps out into a
 * tail `TAIL` past its bounds.
 */
private class BubbleShape(val mine: Boolean, val above: Boolean, val below: Boolean, val tail: Boolean = false) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val unit = density.density
        val round = 18 * unit
        val near = { joined: Boolean -> CornerRadius(if (joined) 6 * unit else round) }
        val far = CornerRadius(round)
        val bottom = if (tail) CornerRadius.Zero else near(below)
        val rect = RoundRect(
            Rect(Offset.Zero, size),
            topLeft = if (mine) far else near(above), topRight = if (mine) near(above) else far,
            bottomRight = if (mine) bottom else far, bottomLeft = if (mine) far else bottom,
        )
        val path = Path().apply { addRoundRect(rect) }
        if (!tail) return Outline.Generic(path)
        val x = if (mine) size.width else 0f
        val away = if (mine) unit else -unit
        val y = size.height
        val tip = Path().apply {
            moveTo(x, y - round)
            cubicTo(x, y - 6 * unit, x + away * TAIL * 0.5f, y - unit, x + away * TAIL, y)
            cubicTo(x + away * TAIL * 0.2f, y + 0.5f * unit, x - away * 6, y - 0.5f * unit, x - away * 12, y - 3 * unit)
            lineTo(x - away * 18, y - round)
            close()
        }
        return Outline.Generic(Path.combine(PathOperation.Union, path, tip))
    }
}

/** A bubble's flat fill, as Messages draws one: yours on the accent color, the other side's on Messages' gray. */
@Composable
private fun Modifier.fill(mine: Boolean, pending: Boolean, shape: Shape): Modifier {
    val look = LocalColors.current
    return alpha(if (pending) 0.6f else 1f).background(if (mine) look.accent else look.chatBubble, shape)
}

/**
 * One message, 17 on 22 lines, hugging its text. Markdown's bold, italics and code drawn, and its links and web
 * addresses underlined in the text's color. Its text is iOS's non-editable UITextView: held, it selects with the
 * system's handles and Copy; a link tapped opens, and held offers Open Link and Copy Link.
 */
@Composable
private fun Bubble(item: Item.Words, shape: Shape, widest: Dp) {
    Box(Modifier.widthIn(max = widest).fill(item.mine, item.pending, shape).padding(horizontal = 12.dp, vertical = 7.dp)) {
        Words(item.text, item.mine)
    }
}

/** A message's words, in its bubble or under an album's photos. */
@Composable
private fun Words(said: String, mine: Boolean) {
    val look = LocalColors.current
    val actions = LocalActions.current
    val hold = LocalHold.current
    val text = remember { arrayOfNulls<TextLayoutResult>(1) }
    val written = remember(said) { markdown(said, actions::openLink) }
    var bounds by remember { mutableStateOf(Rect.Zero) }
    SelectionContainer {
        BasicText(
            written,
            style = LINES.copy(color = if (mine) look.accentLabel else look.label),
            onTextLayout = { text[0] = it },
            modifier = Modifier.onGloballyPositioned { bounds = it.boundsInWindow() }
                .heldLink({ position -> text[0]?.let { written.link(it, position) } }) { url ->
                    hold(
                        Held(
                            bounds, Held.Shows.Text(url), listed = true,
                            actions = listOf(
                                Held.Action("safari", "Open Link") { actions.openLink(url) },
                                Held.Action("doc.on.doc", "Copy Link") { actions.copyLink(url) },
                            ),
                        ),
                    )
                }
                .hugLines { text[0] },
        )
    }
}

/** As wide as the text's longest line, as UILabel's `sizeThatFits` gives a wrapped label, not the whole width allowed. */
private fun Modifier.hugLines(lines: () -> TextLayoutResult?) = layout { measurable, constraints ->
    val placeable = measurable.measure(constraints)
    val laid = lines()
    val width = if (laid == null) placeable.width else
        (0 until laid.lineCount).maxOf { ceil(laid.getLineRight(it) - laid.getLineLeft(it)).toInt() }
    layout(width.coerceIn(constraints.minWidth, placeable.width), placeable.height) { placeable.place(0, 0) }
}

/** A file that isn't a photo, as its name after a document glyph. */
@Composable
private fun FileBubble(item: Item.Document, shape: Shape, widest: Dp) {
    val look = LocalColors.current
    val color = if (item.mine) look.accentLabel else look.label
    Row(
        Modifier.widthIn(max = widest).fill(item.mine, item.pending, shape).padding(horizontal = 12.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Glyph("doc", color, DOC_GLYPH.dp)
        Text(" " + item.file.name, color = color, style = LINES, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** A photo as its extension serves it, with the extension's token. */
private fun photo(context: Context, url: String, token: String?) = ImageRequest.Builder(context).data(url).apply {
    token?.let { httpHeaders(NetworkHeaders.Builder().set("Authorization", "Bearer $it").build()) }
}.build()

/**
 * A message's photos as Telegram groups them, as iOS's `AlbumBubble`: one bubble, the photos in rows across its width
 * 2 apart, each row as tall as its photos' shapes make it, and the words under them in the same bubble, its color a rim
 * round the photos. One photo alone is up to 240 wide and 320 tall. Each takes its shape before it comes when the file
 * says its size. A tap on a photo opens it large; held, it shows larger above Copy.
 */
@Composable
private fun AlbumBubble(item: Item.Album, above: Boolean, below: Boolean, widest: Dp, open: (Opened) -> Unit) {
    val look = LocalColors.current
    val came = remember(item.photos) { mutableStateMapOf<String, Pair<Double, Double>>() }
    val shapes = item.photos.map { picture ->
        val (width, height) = came[picture.url]
            ?: picture.file.width?.let { width -> picture.file.height?.let { width to it } } ?: (4.0 to 3.0)
        if (width > 0 && height > 0) (width / height).toFloat() else 4f / 3
    }
    val captioned = item.text.isNotEmpty()
    val rim = if (captioned) ALBUM_RIM else 0f
    val frames = albumFrames(shapes, minOf(widest.value, ALBUM_WIDTH) - 2 * rim)
    val photos = Size(frames.maxOf { it.right }, frames.maxOf { it.bottom })
    val photosShape = if (captioned) RoundedCornerShape(topStart = 16.dp, topEnd = 16.dp) else BubbleShape(item.mine, above, below)
    Column(
        Modifier.width((photos.width + 2 * rim).dp).alpha(if (item.pending) 0.6f else 1f).then(
            if (captioned) Modifier.background(if (item.mine) look.accent else look.chatBubble, BubbleShape(item.mine, above, below, tail = !below))
            else Modifier,
        ),
    ) {
        Box(Modifier.padding(start = rim.dp, top = rim.dp, end = rim.dp).size(photos.width.dp, photos.height.dp).clip(photosShape)) {
            item.photos.forEachIndexed { index, picture ->
                AlbumPhoto(picture, frames[index], open) { came[picture.url] = it }
            }
        }
        if (captioned) Box(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 7.dp)) { Words(item.text, item.mine) }
    }
}

/**
 * The photos' places in a block `width` wide: one alone at its own shape, or rows of them, each row filling the width,
 * as tall as its photos' `shapes` (width over height) make it within a quarter and three quarters of the width.
 */
private fun albumFrames(shapes: List<Float>, width: Float): List<Rect> {
    if (shapes.size == 1) {
        val wide = minOf(width, PHOTO_WIDTH)
        val tall = minOf(wide / shapes[0], PHOTO_HEIGHT)
        return listOf(Rect(0f, 0f, (tall * shapes[0]).roundToInt().toFloat(), tall.roundToInt().toFloat()))
    }
    val frames = mutableListOf<Rect>()
    var y = 0f
    var at = 0
    for (count in albumRows(shapes.size)) {
        val row = shapes.subList(at, at + count)
        val room = width - ALBUM_GAP * (count - 1)
        val sum = row.sum()
        val height = (room / sum).coerceIn(width / 4, width * 0.75f).roundToInt().toFloat()
        var x = 0f
        row.forEachIndexed { index, shape ->
            val tile = if (index == count - 1) width - x else (room * shape / sum).roundToInt().toFloat()
            frames += Rect(x, y, x + tile, y + height)
            x += tile + ALBUM_GAP
        }
        y += height + ALBUM_GAP
        at += count
    }
    return frames
}

/** How many photos go in each row: one row for one or two, a wide one over two for three, else rows of two and three, the twos first. */
private fun albumRows(count: Int): List<Int> {
    if (count <= 2) return if (count == 0) emptyList() else listOf(count)
    if (count == 3) return listOf(1, 2)
    val rows = (count + 2) / 3
    val base = count / rows
    val more = count % rows
    return List(rows - more) { base } + List(more) { base + 1 }
}

/** One of an album's photos, square cornered at `frame`, the album rounding the whole; `came` with its size once it does. */
@Composable
private fun AlbumPhoto(picture: Picture, frame: Rect, open: (Opened) -> Unit, came: (Pair<Double, Double>) -> Unit) {
    val look = LocalColors.current
    val context = LocalContext.current
    val chats = LocalChats.current
    val request = remember(picture.url) { photo(context, picture.url, chats.token) }
    var size by remember(picture.url) { mutableStateOf(picture.file.width?.let { width -> picture.file.height?.let { width to it } }) }
    var loaded by remember(picture.url) { mutableStateOf(false) }
    val (width, height) = size?.takeIf { it.first > 0 && it.second > 0 } ?: (4.0 to 3.0)
    val opened = { Opened(picture.file, picture.url, request, width.toInt().coerceAtLeast(1), height.toInt().coerceAtLeast(1)) }
    var bounds by remember { mutableStateOf(Rect.Zero) }
    Box(
        Modifier.offset(frame.left.dp, frame.top.dp).size(frame.width.dp, frame.height.dp).background(look.key)
            .onGloballyPositioned { bounds = it.boundsInWindow() }.heldAway(bounds)
            .held(loaded, { bounds }, opened, { if (loaded) open(opened()) }),
    ) {
        AsyncImage(
            request, picture.file.name, imageLoader(), contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize(),
            onSuccess = {
                loaded = true
                val shape = it.result.image.width.toDouble() to it.result.image.height.toDouble()
                size = shape
                came(shape)
            },
        )
    }
}

/** The red ! beside a message that didn't go, as Telegram marks one. */
@Composable
private fun NotSent() {
    Glyph(
        "exclamationmark.circle.fill", LocalColors.current.record, MARK.dp,
        Modifier.semantics { contentDescription = "Not sent" },
    )
}

/** A tap does `tapped`; a hold, once the photo has come, shows it larger above Copy, which copies the original file. */
@Composable
private fun Modifier.held(loaded: Boolean, bounds: () -> Rect, photo: () -> Opened, tapped: () -> Unit): Modifier {
    val hold = LocalHold.current
    val actions = LocalActions.current
    return pointerInput(loaded) {
        detectTapGestures(
            onTap = { tapped() },
            onLongPress = {
                if (!loaded) return@detectTapGestures
                val shown = photo()
                hold(
                    Held(
                        bounds(), Held.Shows.Image(shown.request, shown.width, shown.height, photo = true), listed = true,
                        actions = listOf(Held.Action("doc.on.doc", "Copy") { actions.copyPhoto(shown.url, shown.file.type) }),
                    ),
                )
            },
        )
    }
}

/** A photo opened from its bubble, as large as the messages, over them until a tap closes it; held, it's the bubble's. */
@Composable
private fun PhotoView(photo: Opened, close: () -> Unit) {
    val look = LocalColors.current
    var bounds by remember { mutableStateOf(Rect.Zero) }
    Box(
        Modifier.fillMaxSize().background(look.card).onGloballyPositioned { bounds = it.boundsInWindow() }
            .held(true, { bounds }, { photo }, close).padding(8.dp),
    ) {
        AsyncImage(photo.request, photo.file.name, imageLoader(), contentScale = ContentScale.Fit, modifier = Modifier.fillMaxSize())
    }
}

/** The link under `position` in text laid out as `layout`, if any. */
private fun AnnotatedString.link(layout: TextLayoutResult, position: Offset): String? {
    val line = layout.getLineForVerticalPosition(position.y)
    if (position.x < layout.getLineLeft(line) || position.x > layout.getLineRight(line)) return null
    val at = layout.getOffsetForPosition(position)
    return getLinkAnnotations(at, at + 1).firstNotNullOfOrNull { (it.item as? LinkAnnotation.Url)?.url }
}

/** A long press on a link, taken before selection sees it, as UIKit gives a held link its own menu. */
private fun Modifier.heldLink(linkAt: (Offset) -> String?, held: (String) -> Unit) = pointerInput(Unit) {
    awaitEachGesture {
        val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
        val url = linkAt(down.position) ?: return@awaitEachGesture
        val lifted = withTimeoutOrNull(viewConfiguration.longPressTimeoutMillis) {
            waitForUpOrCancellation(PointerEventPass.Initial)
        }
        if (lifted != null) return@awaitEachGesture
        held(url)
        do {
            val event = awaitPointerEvent(PointerEventPass.Initial)
            event.changes.forEach { it.consume() }
        } while (event.changes.any { it.pressed })
    }
}

/**
 * Markdown's inline marks, as iOS's `AttributedString(markdown:)` reads them: `**bold**`, `*italic*`, `` `code` `` and
 * `[links](…)`, with bare web addresses made links too, as a UITextView's link detector makes them. A link `opens`.
 */
fun markdown(text: String, opens: ((String) -> Unit)? = null): AnnotatedString = buildAnnotatedString {
    val link = { url: String, shown: String ->
        val styles = TextLinkStyles(SpanStyle(textDecoration = TextDecoration.Underline))
        withLink(LinkAnnotation.Url(url, styles) { opens?.invoke(url) }) { append(shown) }
    }
    val plain = { part: String ->
        var from = 0
        for (address in Patterns.WEB_URL.toRegex().findAll(part)) {
            append(part.substring(from, address.range.first))
            link(address.value, address.value)
            from = address.range.last + 1
        }
        append(part.substring(from))
    }
    var at = 0
    val marks = Regex("""\[(.+?)\]\((\S+?)\)|\*\*(.+?)\*\*|__(.+?)__|\*(.+?)\*|_(.+?)_|`(.+?)`""")
    for (found in marks.findAll(text)) {
        plain(text.substring(at, found.range.first))
        val (label, url, bold, under, italic, slanted, code) = found.destructured
        when {
            url.isNotEmpty() -> link(url, label)
            bold.isNotEmpty() || under.isNotEmpty() -> withStyle(SpanStyle(fontWeight = FontWeight.SemiBold)) { append(bold + under) }
            italic.isNotEmpty() || slanted.isNotEmpty() -> withStyle(SpanStyle(fontStyle = FontStyle.Italic)) { append(italic + slanted) }
            else -> withStyle(SpanStyle(fontFamily = FontFamily.Monospace, fontSize = 15.sp)) { append(code) }
        }
        at = found.range.last + 1
    }
    plain(text.substring(at))
}

/**
 * The message box, as iOS's `MessageField`: Liquid Glass, as the tabs, More and the mic around it are, holding what the
 * keys typed (or the placeholder), the caret while the keys are up, growing a line at a time to five, past which it
 * scrolls. Send, solid on the glass, grows in at its end once there's something to send and shrinks away when there
 * isn't. It has no mic of its own: the keyboard's one mic dictates into it as into any field. A tap brings the keys up.
 * Photos go with the words: a paperclip beside the box, as in Telegram, and what's attached above the words in it, each
 * with its ✕, as in Messages. Held, it offers the system's Paste, which attaches copied photos as photos.
 */
@Composable
private fun MessageBox(
    line: Overlay.Line, placeholder: String, caret: Boolean, picking: Boolean, most: Dp, backdrop: com.kyant.backdrop.Backdrop,
) {
    val look = LocalColors.current
    val actions = LocalActions.current
    val photos = LocalChatPhotos.current
    val attached = photos.attached
    var layout by remember { mutableStateOf<TextLayoutResult?>(null) }
    val empty = line.text.isEmpty()
    val canSend = line.text.isNotBlank() || attached.isNotEmpty()
    val scroll = rememberScrollState()
    val shape = RoundedCornerShape(20.dp)
    val paste = rememberBoxPaste()
    var bounds by remember { mutableStateOf(Rect.Zero) }
    // As iOS's `MessageField`: the photos shrink, to 32 at least, where the box has less room than they and a line need.
    val side = floor(minOf(THUMB, maxOf(most.value - (2 * TEXT_INSET + STRIP_PAD + LINE), 32f)))
    Row(Modifier.heightIn(max = most.coerceAtLeast(ATTACH.dp)), verticalAlignment = Alignment.Bottom) {
        Box(
            Modifier.size(ATTACH.dp).glass(CircleShape, backdrop, look.dark, under = look.card).clip(CircleShape)
                .clickable(remember { MutableInteractionSource() }, indication = null, onClick = actions::attach)
                .semantics { contentDescription = "Attach photos" },
            contentAlignment = Alignment.Center,
        ) {
            Glyph(
                "paperclip", if (picking) look.accent else look.label, Glyphs.square(19f).dp,
                weight = if (picking) Glyphs.SEMIBOLD else Glyphs.REGULAR,
            )
        }
        Spacer(Modifier.size(ATTACH_GAP.dp))
        Box(
            Modifier.weight(1f).heightIn(min = 40.dp).glass(shape, backdrop, look.dark, under = look.card)
                .onGloballyPositioned { bounds = it.boundsInRoot() }
                .pointerInput(caret) {
                    detectTapGestures(onTap = { if (!caret) actions.raiseKeys() }, onLongPress = { paste(bounds) })
                },
        ) {
            Column {
                if (attached.isNotEmpty()) Attached(attached, side)
                Box(
                    Modifier.heightIn(max = (22 * 5 + 18).dp).verticalScroll(scroll)
                        .padding(start = 14.dp, end = (BUTTON + 2 * MARGIN).dp, top = TEXT_INSET.dp, bottom = TEXT_INSET.dp),
                ) {
                    BasicText(
                        if (empty) AnnotatedString(placeholder) else AnnotatedString(line.text),
                        style = LINES.copy(color = if (empty) look.secondary else look.label),
                        maxLines = if (empty) 1 else Int.MAX_VALUE, overflow = TextOverflow.Ellipsis,
                        onTextLayout = { layout = it },
                        modifier = Modifier.fillMaxWidth().drawWithContent {
                            drawContent()
                            val shown = layout ?: return@drawWithContent
                            if (!caret) return@drawWithContent
                            val at = if (empty) 0 else line.caret.coerceIn(0, line.text.length)
                            val rect = shown.getCursorRect(at)
                            val height = 24.dp.toPx()
                            drawRect(look.accent, Offset(rect.left, rect.center.y - height / 2), Size(2.dp.toPx(), height))
                        },
                    )
                }
            }
            LaunchedEffect(line.text) { scroll.scrollTo(scroll.maxValue) }
            val motion = spring<Float>(dampingRatio = 1 - BUTTON_BOUNCE, stiffness = (2 * PI / BUTTON_SPRING).let { (it * it).toFloat() })
            val send by animateFloatAsState(if (canSend) 1f else 0f, motion, label = "send")
            Box(
                Modifier.align(Alignment.BottomEnd).padding(MARGIN.dp).size(BUTTON.dp).appear(send)
                    .background(look.accent, CircleShape)
                    .clickable(remember { MutableInteractionSource() }, indication = null, enabled = canSend) { actions.send() }
                    .semantics { contentDescription = "Send" },
                contentAlignment = Alignment.Center,
            ) { Glyph("arrow.up", look.accentLabel, SEND_GLYPH.dp, weight = Glyphs.SEMIBOLD) }
        }
    }
}

/**
 * The attached photos in a row inside the box, above the words and in line with them, each `side` square, rounded,
 * with its ✕; the newest scrolled into view.
 */
@Composable
private fun Attached(attached: List<ChatPhotos.Photo>, side: Float) {
    val look = LocalColors.current
    val photos = LocalChatPhotos.current
    val context = LocalContext.current
    val row = rememberLazyListState()
    LaunchedEffect(attached.size) { row.scrollToItem(attached.lastIndex.coerceAtLeast(0)) }
    LazyRow(
        Modifier.padding(start = 14.dp, top = STRIP_PAD.dp, end = STRIP_PAD.dp).height(side.dp),
        state = row, horizontalArrangement = Arrangement.spacedBy(STRIP_PAD.dp),
    ) {
        itemsIndexed(attached, key = { _, photo -> photo.name }) { index, photo ->
            Box(Modifier.size(side.dp)) {
                AsyncImage(
                    remember(photo) { ImageRequest.Builder(context).data(photo.file(context)).build() }, "Photo", imageLoader(),
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize().clip(RoundedCornerShape(12.dp)).background(look.key),
                )
                Box(
                    Modifier.align(Alignment.TopEnd).padding(top = 4.dp, end = 4.dp).size(22.dp).clip(CircleShape)
                        .background(Color.Black.copy(alpha = 0.55f))
                        .clickable(remember { MutableInteractionSource() }, indication = null) { photos.remove(index) }
                        .semantics { contentDescription = "Remove photo" },
                    contentAlignment = Alignment.Center,
                ) { Glyph("xmark", Color.White, Glyphs.square(9f).dp, weight = Glyphs.BOLD) }
            }
        }
    }
}

/**
 * The system's text toolbar over the box, offering Paste while there's something copied: photos are attached, as the
 * box's own Paste attaches them on iOS, and anything else is typed into the box as text.
 */
@Composable
private fun rememberBoxPaste(): (Rect) -> Unit {
    val toolbar = LocalTextToolbar.current
    val context = LocalContext.current
    val actions = LocalActions.current
    val photos = LocalChatPhotos.current
    return { bounds ->
        val clipboard = context.getSystemService(android.content.ClipboardManager::class.java)
        val clip = runCatching { clipboard.primaryClip }.getOrNull()
        if (clip != null && clip.itemCount > 0) {
            toolbar.showMenu(bounds, onPasteRequested = {
                toolbar.hide()
                val images = (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri }
                    .filter { context.contentResolver.getType(it)?.startsWith("image/") == true }
                if (images.isNotEmpty()) photos.paste(images)
                else clip.getItemAt(0).coerceToText(context)?.toString()?.takeIf { it.isNotEmpty() }?.let(actions::paste)
            })
        }
    }
}

/** Grown in from half its size and faded in as `shown` goes from 0 to 1. */
private fun Modifier.appear(shown: Float) = graphicsLayer {
    alpha = shown.coerceIn(0f, 1f)
    val scale = 0.5f + 0.5f * shown
    scaleX = scale
    scaleY = scale
}

/**
 * Chats' shelf in the menu: a card for each chat, pinned first, its name over its latest line, three to the width as
 * the clipboard's cards are; a tap opens that chat.
 */
@Composable
fun ChatShelf() {
    val chats = LocalChats.current
    val actions = LocalActions.current
    val look = LocalColors.current
    val notice = when {
        !chats.listed -> "Loading chats…"
        chats.list.isEmpty() -> chats.problem ?: "No chats yet."
        else -> null
    }
    if (notice != null) return Empty(notice)
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val card = (maxWidth - ITEM_GAP * 2) / 3
        val height = maxHeight
        val row = rememberLazyListState()
        LazyRow(Modifier.fillMaxSize(), state = row, horizontalArrangement = Arrangement.spacedBy(ITEM_GAP)) {
            items(chats.list, key = { it.service.name + "/" + it.id }) { chat ->
                Pressable(Modifier.size(card, height), CARD_RADIUS, onClick = { actions.openChat(chat.key) }) {
                    val inner = height - 16.dp
                    val latest = chat.line?.let { markdown(it).text }?.takeIf { inner >= 30.dp }
                    val name = @Composable { modifier: Modifier ->
                        Text(
                            chat.name, color = look.label, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, maxLines = 1,
                            overflow = TextOverflow.Ellipsis, modifier = modifier,
                        )
                    }
                    Box(Modifier.fillMaxSize().padding(horizontal = 10.dp, vertical = 8.dp), contentAlignment = Alignment.CenterStart) {
                        if (latest == null) name(Modifier)
                        else Column(Modifier.fillMaxSize()) {
                            Box(Modifier.height(18.dp), contentAlignment = Alignment.CenterStart) { name(Modifier) }
                            Text(
                                latest, color = look.secondary, fontSize = 12.sp, lineHeight = 14.sp,
                                maxLines = maxOf(((inner.value - 20) / 14).toInt(), 1), overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.padding(top = 2.dp),
                            )
                        }
                    }
                }
            }
        }
    }
}

/**
 * Messages' 17 on 22 lines, each its full 22 as UIKit sets them, where Compose trims the first's top and last's bottom,
 * tracked as wide as SF Pro runs there.
 */
private val LINES = TextStyle(
    fontSize = 17.sp, lineHeight = 22.sp, letterSpacing = Tracking.at(17f),
    lineHeightStyle = LineHeightStyle(LineHeightStyle.Alignment.Center, LineHeightStyle.Trim.None),
)
/** How far the last bubble of a run's tail reaches past it, kept clear at both edges, as iOS's `ChatThread.tail`. */
private const val TAIL = 6f
/** The document and send glyphs drawn as large as SF's `doc` and `arrow.up` at 15 points, 14 × 17.4 and 15 × 17.7. */
private const val DOC_GLYPH = 22f
private const val SEND_GLYPH = 21.6f
/** At most this many of a chat's latest messages are kept on show, as the extension sends them. */
private const val SHOWN = 40
/** As iOS's `ChatThread`: messages fade out over a line and a bit under the tabs, and over less into the box. */
private const val TOP_FADE = 28f
private const val BOTTOM_FADE = 10f
/** As iOS's `ImageBubble`: one photo alone. */
private const val PHOTO_WIDTH = 240f
private const val PHOTO_HEIGHT = 320f
/** As iOS's `AlbumBubble`: its widest, the gap between its photos, and the rim round them when words are under them. */
private const val ALBUM_WIDTH = 300f
private const val ALBUM_GAP = 2f
private const val ALBUM_RIM = 2f
/** As iOS's `ChatThread`: the mark on a message that didn't go, 22 points drawn in a 24 square, 6 from its bubble. */
private const val MARK = 24f
private const val MARK_GAP = 6f
/** As iOS's `PanelView`: the box's gap above, and the messages' least room while it grows. */
private const val BOX_GAP = 6f
private const val MESSAGES_LEAST = 46f
/** As iOS's `MessageField`: the words' inset above and below, and their line. */
private const val TEXT_INSET = 9f
private const val LINE = 22f
/** As iOS's `MessageField`: the paperclip's circle and its gap to the box, the attached photos' side and spacing. */
private const val ATTACH = 40f
private const val ATTACH_GAP = 8f
private const val THUMB = 76f
private const val STRIP_PAD = 8f
/** As iOS's `MessageField`: send's side and margin, and the spring it grows in on. */
private const val BUTTON = 28f
private const val MARGIN = 6f
private const val BUTTON_SPRING = 0.3f
private const val BUTTON_BOUNCE = 0.2f
