package com.pulsenav.app.notifications

import io.kotest.core.spec.style.FunSpec

class NotificationParserTest : FunSpec({
    val own = "com.pulsenav.app"
    val pkg = "com.whatsapp"

    fun input(
        packageName: String = pkg,
        flags: Int = 0,
        category: String? = null,
        isMessagingStyle: Boolean = false,
        styleMessages: List<StyleMessageInput> = emptyList(),
        conversationTitle: CharSequence? = null,
        title: CharSequence? = null,
        text: CharSequence? = null,
        bigText: CharSequence? = null,
        actions: List<ActionInput> = emptyList(),
    ) = ParsedNotificationInput(
        packageName = packageName, key = "key1", postTimeMs = 9_000L, flags = flags,
        category = category, isMessagingStyle = isMessagingStyle, styleMessages = styleMessages,
        conversationTitle = conversationTitle, title = title, text = text, bigText = bigText,
        senderUri = null, actions = actions,
    )

    fun parse(i: ParsedNotificationInput, enabled: Boolean = true) =
        NotificationParser.parse(i, enabled, own)

    fun styled(vararg m: StyleMessageInput, conv: CharSequence? = null) =
        input(isMessagingStyle = true, styleMessages = m.toList(), conversationTitle = conv)

    test("MessagingStyle takes the latest message, its sender and its timestamp") {
        val r = parse(
            styled(
                StyleMessageInput("old", 1L, "Ann"),
                StyleMessageInput("new", 5L, "Bob"),
                StyleMessageInput("older", 2L, "Cy"),
            ).copy(title = "Ignored", text = "Ignored"),
        )!!
        check(r.body == "new" && r.senderName == "Bob" && r.timestampMs == 5L)
    }

    test("equal timestamps pick the last in list order") {
        val r = parse(styled(StyleMessageInput("a", 3L, "Ann"), StyleMessageInput("b", 3L, "Bob")))!!
        check(r.body == "b" && r.senderName == "Bob")
    }

    test("MessagingStyle sender falls back to conversation title, then Unknown") {
        val withConv = parse(styled(StyleMessageInput("hi", 1L, " "), conv = "Family"))!!
        check(withConv.senderName == "Family")
        val none = parse(styled(StyleMessageInput("hi", 1L, null)))!!
        check(none.senderName == NotificationParser.UNKNOWN_SENDER)
    }

    test("fallback uses title and big text, then text, with post time") {
        val big = parse(input(category = "msg", title = "Ann", text = "short", bigText = "long body"))!!
        check(big.senderName == "Ann" && big.body == "long body" && big.timestampMs == 9_000L)
        val plain = parse(input(category = "msg", title = "Ann", text = "short"))!!
        check(plain.body == "short")
        val untitled = parse(input(category = "msg", text = "short"))!!
        check(untitled.senderName == "Unknown")
    }

    test("body truncates to 500 and sender to 64 characters") {
        val r = parse(input(category = "msg", title = "s".repeat(100), text = "b".repeat(900)))!!
        check(r.body.length == 500)
        check(r.senderName.length == 64)
        val exact = parse(input(category = "msg", title = "s", text = "b".repeat(500)))!!
        check(exact.body.length == 500)
    }

    test("truncation does not split a surrogate pair") {
        val body = "a".repeat(499) + "\uD83D\uDE00"
        val r = parse(input(category = "msg", title = "x", text = body))!!
        check(r.body.length == 499)
    }

    test("own package is rejected") {
        check(parse(input(packageName = own, category = "msg", text = "hi")) == null)
    }

    test("disabled allow-list entry is rejected") {
        check(parse(input(category = "msg", text = "hi"), enabled = false) == null)
    }

    test("group summary, ongoing and foreground service flags are rejected") {
        for (f in listOf(
            NotificationParser.FLAG_GROUP_SUMMARY,
            NotificationParser.FLAG_ONGOING_EVENT,
            NotificationParser.FLAG_FOREGROUND_SERVICE,
        )) {
            check(parse(input(flags = f, category = "msg", text = "hi")) == null)
        }
        check(parse(input(flags = 0x1, category = "msg", text = "hi")) != null)
    }

    test("non-message notification is rejected") {
        check(parse(input(category = "call", text = "hi")) == null)
        check(parse(input(text = "hi")) == null)
        check(parse(input(isMessagingStyle = true, text = "hi")) == null)
    }

    test("blank or null body creates nothing") {
        check(parse(input(category = "msg", title = "Ann", text = null)) == null)
        check(parse(input(category = "msg", title = "Ann", text = "  \n\t ")) == null)
        check(parse(styled(StyleMessageInput("   ", 1L, "Ann"))) == null)
    }

    test("redacted placeholder passes through as ordinary text") {
        val r = parse(input(category = "msg", title = "Ann", text = "Sensitive notification content hidden"))!!
        check(r.body == "Sensitive notification content hidden")
    }

    test("an unreadable field drops the notification without throwing") {
        val bad = object : CharSequence {
            override val length: Int get() = throw IllegalStateException("unreadable")
            override fun get(index: Int): Char = throw IllegalStateException("unreadable")
            override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = throw IllegalStateException()
            override fun toString(): String = throw IllegalStateException("unreadable")
        }
        check(parse(input(category = "msg", title = "Ann", text = bad)) == null)
        check(parse(styled(StyleMessageInput(bad, 1L, "Ann"))) == null)
        check(parse(input(category = "msg", title = bad, text = "hi")) == null)
    }

    test("reply action prefers semantic reply, else first with RemoteInput") {
        val a = ActionInput(hasRemoteInput = true, isSemanticReply = false, handle = "a")
        val b = ActionInput(hasRemoteInput = true, isSemanticReply = true, handle = "b")
        val noInput = ActionInput(hasRemoteInput = false, isSemanticReply = true, handle = "c")
        val semantic = parse(input(category = "msg", text = "hi", actions = listOf(noInput, a, b)))!!
        check(semantic.canReply && semantic.replyActionHandle == "b")
        val first = parse(input(category = "msg", text = "hi", actions = listOf(noInput, a)))!!
        check(first.replyActionHandle == "a")
        val none = parse(input(category = "msg", text = "hi", actions = listOf(noInput)))!!
        check(!none.canReply && none.replyActionHandle == null)
    }
})
