import Foundation

public enum CampaignSpeaker: String, CaseIterable, Sendable {
    case mike
    case jeff
    case greg
    case dana

    public init(_ boss: CampaignBoss) {
        switch boss {
        case .mike: self = .mike
        case .jeff: self = .jeff
        case .greg: self = .greg
        }
    }

    public var boss: CampaignBoss? {
        switch self {
        case .mike: .mike
        case .jeff: .jeff
        case .greg: .greg
        case .dana: nil
        }
    }
}

public enum CampaignTrigger: String, CaseIterable, Sendable {
    case aheadMorning
    case closeMorning
    case behindMorning
    case bonusWon
    case bonusMissed
    case youTookLead
    case bossTookLead
    case ringClosed
    case restDay
    case lastDay
    case win
    case loss
    case rematch
    case restDays
    case title

    public static func morning(_ standing: CampaignFightScore.Standing) -> Self {
        switch standing {
        case .playerLeading: .aheadMorning
        case .close: .closeMorning
        case .playerBehind: .behindMorning
        }
    }

    public var picksBonus: Bool {
        switch self {
        case .aheadMorning, .closeMorning, .behindMorning, .lastDay: true
        default: false
        }
    }
}

public struct CampaignReply: Equatable, Sendable {
    public let text: String
    public let answer: String
    public var bonus: CampaignBonus?
    public var picks = false

    public init(_ text: String, _ answer: String, bonus: CampaignBonus? = nil, picks: Bool = false) {
        self.text = text
        self.answer = answer
        self.bonus = bonus
        self.picks = picks
    }
}

public struct CampaignLine: Equatable, Sendable {
    public let speaker: CampaignSpeaker
    public let trigger: CampaignTrigger
    public let text: String
    public let replies: [CampaignReply]

    public init(speaker: CampaignSpeaker, trigger: CampaignTrigger, text: String, replies: [CampaignReply]) {
        self.speaker = speaker
        self.trigger = trigger
        self.text = text
        self.replies = replies
    }
}

public enum CampaignLines {
    public static func triggers(for speaker: CampaignSpeaker) -> [CampaignTrigger] {
        switch speaker {
        case .dana: [.restDays, .win, .loss, .title]
        case .mike: CampaignTrigger.allCases.filter { $0 != .restDays && $0 != .title }
        case .jeff, .greg: CampaignTrigger.allCases.filter { $0 != .title }
        }
    }

    public static func count(_ speaker: CampaignSpeaker) -> Int {
        triggers(for: speaker).reduce(0) { $0 + texts(speaker, $1).count }
    }

    public static func line(
        _ speaker: CampaignSpeaker,
        _ trigger: CampaignTrigger,
        pick: Int,
        values: [String: String] = [:]
    ) -> CampaignLine? {
        let pool = texts(speaker, trigger)
        guard !pool.isEmpty else { return nil }
        let text = pool[((pick % pool.count) + pool.count) % pool.count]
        return CampaignLine(
            speaker: speaker,
            trigger: trigger,
            text: fill(text, values),
            replies: replies(speaker, trigger).map { CampaignReply(fill($0.text, values), fill($0.answer, values)) }
        )
    }

    public static func fill(_ text: String, _ values: [String: String]) -> String {
        values.reduce(text) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) }
    }

    public static func bonusReply(_ boss: CampaignBoss, _ bonus: CampaignBonus?) -> CampaignReply {
        let pair: (String, String) = switch (boss, bonus?.kind) {
        case (.mike, nil): ("Not today, Mike.", "Fine. Rest is part of the program. Probably.")
        case (.mike, .move?): ("Does it depend?", "It depends. On whether you hit {target}. Smart people do.")
        case (.mike, _): ("Watch me.", "Good. {target}. Stimulus, not fatigue. Go.")
        case (.jeff, nil): ("Not today, Jeff.", "Noted. Skipping is also data.")
        case (.jeff, _): ("Run the poll.", "Chat voted. Your {ring} ring, {target}. Sample size: you.")
        case (.greg, nil): ("Rest day for me.", "REST?? I don’t know that word.")
        case (.greg, .allRings?): ("All three rings.", "ALL THREE. NO EXCUSES. NO GARBAGE.")
        case (.greg, _): ("Harder than last time.", "BEAT YESTERDAY’S {yesterday}. HARDER THAN LAST TIME!")
        }
        return CampaignReply(pair.0, pair.1, bonus: bonus, picks: true)
    }

    public static func texts(_ speaker: CampaignSpeaker, _ trigger: CampaignTrigger) -> [String] {
        switch speaker {
        case .mike: mike(trigger)
        case .jeff: jeff(trigger)
        case .greg: greg(trigger)
        case .dana: dana(trigger)
        }
    }

    public static func replies(_ speaker: CampaignSpeaker, _ trigger: CampaignTrigger) -> [CampaignReply] {
        guard !trigger.picksBonus else { return [] }
        switch speaker {
        case .mike: return mikeReplies(trigger)
        case .jeff: return jeffReplies(trigger)
        case .greg: return gregReplies(trigger)
        case .dana: return danaReplies(trigger)
        }
    }

    private static func mike(_ trigger: CampaignTrigger) -> [String] {
        switch trigger {
        case .aheadMorning: [
            "You’re up {lead}. It depends on whether that’s sustainable. It probably isn’t.",
            "Ahead by {lead}. Interesting. I’ll need to rethink my volume.",
            "You’re leading. Statistically, that happens to smart people sometimes.",
            "{lead} points up. That’s a lot of stimulus. Is your fatigue managed? Asking for me.",
            "Up {lead} on me. I’m not upset. This is me being very calm.",
            "You’re winning. I’ve already written the paper on why.",
            "That was hard. I'm a little bit out of breath.",
        ]
        case .closeMorning: [
            "It’s close. Which means it depends. On you, mostly.",
            "Within {lead} points. That’s a rounding error. I don’t make rounding errors.",
            "Neck and neck. Good stimulus, manageable fatigue. For me.",
            "We'll see how many I get this one. Let's give it a shot.",
            "Close. I’d explain the math, but you’d need a bigger brain.",
            "Tied up, basically. Time to find out who’s smarter.",
            "Dead even. My recoverable volume says I win this.",
        ]
        case .behindMorning: [
            "Down {lead}. It depends. Mostly on whether you get off the couch.",
            "You’re behind by {lead}. Your stimulus was fine. Your effort, less so.",
            "…on a raw IQ scale, smarter than almost every coach. Maybe every coach.",
            "{lead} behind. I’d call it junk volume, but there wasn’t much volume.",
            "Behind. Don’t worry, most people can’t keep up with a brain like this.",
            "I got pretty far, pretty jacked, pretty lean.",
            "You’re trailing by {lead}. Smart people adjust. Adjust.",
        ]
        case .bonusWon: [
            "You hit the homework. Grade: acceptable.",
            "Homework done. Stimulus achieved. I’m mildly impressed.",
            "+{bonus}. You did the reps. I checked.",
            "That's a fine reason. There you go.",
            "Target met. Your recoverable volume is higher than I modeled.",
            "Bonus earned. Don’t let it go to your head. Leave that to me.",
        ]
        case .bonusMissed: [
            "Missed the homework. It depends on your excuse. It’s probably bad.",
            "No bonus. Not enough stimulus. Too much couch.",
            "You didn’t hit {target}. A smart person would have.",
            "Homework incomplete. I’m not mad. I’m disappointed, in a very smart way.",
            "Missed it. Maybe the target was above your recoverable volume. Maybe.",
            "Zero bonus points. That’s a number I know well. From other people.",
        ]
        case .youTookLead: [
            "You took the lead. I’m going to need a minute. And a second lunch.",
            "I wish. You know, there's levels to this. That ain't me.",
            "Ahead of me now. It depends how long you can keep that up.",
            "Lead change. I didn’t see that in the data. The data was wrong.",
            "No, I was very upset. I was actually me being very upset.",
            "You passed me. Your stimulus to fatigue ratio is… annoying.",
        ]
        case .bossTookLead: [
            "I’m ahead now. Smart training. Look it up.",
            "The lead’s mine. You were doing junk volume.",
            "Up {lead}. This is what happens when you think before you train.",
            "I took the lead. It didn’t even depend on anything.",
            "I'm expressing my best abilities in a focused, regimented manner, and I'm really going to push myself.",
            "Back on top. Recoverable volume wins again.",
        ]
        case .ringClosed: [
            "{ring} ring closed. Enough stimulus. Don’t go chasing fatigue now.",
            "You closed {ring}. Good. Now be smart about the rest.",
            "{ring} done. Statistically, you’re almost a professional.",
            "Closed {ring}. I would have done it earlier. Probably.",
            "{ring} ring closed. Do you want a gold star? I don’t give gold stars.",
            "Nice {ring} ring. Recoverable. Repeatable. Mildly threatening.",
        ]
        case .restDay: [
            "You rested yesterday. Rest is part of the program. Probably.",
            "A rest day. It depends on whether you needed it. You didn’t.",
            "Low day yesterday. Deload? Smart. Or lazy. It depends.",
            "Yesterday was quiet. Fatigue managed, I suppose.",
            "You took a day off. I took a day on. Interesting choice.",
        ]
        case .lastDay: [
            "Last day. You need {need} to catch me. It depends. On {need}.",
            "Day 7. You need {need}. Be smart about it. If you can.",
            "Final day. {need} points to pass me. I’ve done the math. You haven’t.",
            "Last day. I’ve run the numbers. You need {need}. Good luck, I guess.",
            "Day 7. {need} points. Maximum stimulus, minimum excuses.",
        ]
        case .win: [
            "You beat me. Science needs a minute. I need a second lunch.",
            "You won. I’ll be writing about this. Mostly excuses.",
            "Fair win. I’d say it depends, but it doesn’t. You were better.",
            "I don't have the fundamental endurance to do things that are really, really important.",
        ]
        case .loss: [
            "It depends. Mostly on you. This week it depended on me.",
            "I win. Smarter training, smarter fighter.",
            "Better luck next week. Bring more stimulus.",
            "I won. Not surprised. Mildly bored.",
        ]
        case .rematch: [
            "Rematch. Same professor, same lesson.",
            "Back for more? Admirable. Unwise. It depends.",
            "Round two. I’ve already adjusted my volume. Have you?",
        ]
        case .restDays, .title: []
        }
    }

    private static func jeff(_ trigger: CampaignTrigger) -> [String] {
        switch trigger {
        case .aheadMorning: [
            "You’re up {lead}. Small sample. I need a bigger one.",
            "Ahead by {lead}. I polled chat. They’re shocked too.",
            "Interesting. You’re leading. Correlation isn’t causation.",
            "Up {lead}. The data says you. I want a second study.",
            "You’re ahead. I’ve submitted this for peer review.",
            "Training volume. This has been cited as being the main driver of hypertrophy. But were we all kind of wrong?",
            "{lead} ahead. One week isn’t enough data. I’ll be back.",
        ]
        case .closeMorning: [
            "Too close to call. The confidence interval is huge.",
            "Within {lead}. Statistically, that’s a tie.",
            "Heat can help with recovery, but the research isn't super clear yet.",
            "Close. I polled chat. It’s 50/50. Which is not helpful.",
            "However, I do think on a cut a low volume program can make more sense.",
            "Neck and neck. I need more data. Let’s get some today.",
            "Going into our final check-in, I'm feeling good about the cut. I'm a little nervous, but I do think I'm going to hit my target.",
        ]
        case .behindMorning: [
            "You’re down {lead}. The evidence is pretty clear.",
            "I think as long as you're getting one to three reps shy of failure, you're good.",
            "Behind by {lead}. I ran a meta-analysis of you. It’s not great.",
            "{lead} behind. Chat voted. Most of them say you’re resting too much.",
            "You’re trailing. The research suggests moving more. So do I.",
            "Down {lead}. Sample size of one week, but it’s trending my way.",
            "We're going to be able to do really high quality studies that I definitely want to get peer-reviewed and published.",
        ]
        case .bonusWon: [
            "Bonus hit. That’s one data point in your favor.",
            "You hit your weakest ring. I’ll update my model.",
            "+{bonus}. Chat is impressed. I’m cautiously impressed.",
            "Target met. Statistically significant? We’ll see.",
            "You did it. I’ll need to replicate this before I believe it.",
            "Bonus earned. The evidence is starting to like you.",
        ]
        case .bonusMissed: [
            "No bonus. The data doesn’t lie.",
            "Missed {target}. Chat predicted that.",
            "Bonus missed. Your weakest ring is still your weakest ring.",
            "No bonus. That’s consistent with the literature on you.",
            "Missed it. Small sample, but not a good one.",
            "Zero bonus. I’ll add it to the dataset.",
        ]
        case .youTookLead: [
            "You took the lead. I need a bigger sample size.",
            "Lead change. I’m going to need to see the methods.",
            "You passed me. Chat is typing. A lot.",
            "and by the second week, I think I was doing a bit more breaking than dieting.",
            "Ahead of me. That’s an outlier. Probably.",
            "You lead. I’ll be polling chat about this.",
        ]
        case .bossTookLead: [
            "I’m ahead. As the research predicted.",
            "The research does show for the most part that on average higher volume training does lead to more muscle growth.",
            "The lead’s mine. Evidence-based, of course.",
            "Up {lead}. I ran the numbers twice. Still me.",
            "I took the lead. Chat called it.",
            "Back in front. The confidence interval is shrinking.",
        ]
        case .ringClosed: [
            "{ring} closed. Noted in the spreadsheet.",
            "You closed {ring}. That’s a new data point.",
            "{ring} ring done. Peer review pending.",
            "Closed {ring}. I polled chat. They approve.",
            "{ring} closed. The evidence is mounting.",
            "Nice. {ring} closed. Replicate it tomorrow.",
        ]
        case .restDay: [
            "Stretching, it can help with flexibility and range of motion, but for recovery it doesn't seem to be any better than just resting.",
            "Rest day yesterday. The research on rest is mixed. Mostly mixed on you.",
            "Low day. One rest day is fine. The data says so.",
            "You rested. I didn’t. Interesting variable.",
            "Yesterday was a rest day. I logged it.",
        ]
        case .lastDay: [
            "Last day. You need {need}. The data says that’s possible.",
            "Day 7. {need} points. I’ve run the simulation.",
            "Final day. You need {need}. Chat is split.",
            "Last day. {need} to win. Sample size: one day.",
            "Day 7. You need {need}. Let’s collect the final data point.",
        ]
        case .win: [
            "I was wrong. Again.",
            "You won. I’ll publish a correction.",
            "Fair result. The evidence was on your side.",
            "You beat me. Small sample, but I accept it.",
        ]
        case .loss: [
            "The research is clear.",
            "I win. Evidence-based training wins again.",
            "The result’s in. The data was right about you.",
            "I won. Chat called it in the poll.",
        ]
        case .rematch: [
            "Rematch. A bigger sample size. I like it.",
            "Round two. Let’s replicate the result.",
            "Again? Good. More data.",
        ]
        case .restDays: [
            "I’ve read your data. All of it.",
            "I polled chat about you. The results are in.",
            "Mike was a small sample. I’m the replication study.",
            "I’ve studied every one of your days. You have a weakest ring.",
            "Next week we test your hypothesis. It’s wrong.",
            "Chat voted. Most of them think I take this. I agree with chat.",
        ]
        case .title: []
        }
    }

    private static func greg(_ trigger: CampaignTrigger) -> [String] {
        switch trigger {
        case .aheadMorning: [
            "You’re up {lead}?? I’M NOT EVEN WARM YET!",
            "Ahead by {lead}. CUTE. Now go HARDER THAN LAST TIME!",
            "You’re winning. I reviewed your breakfast. GARBAGE.",
            "And I don't care, I'm gonna go train hard.",
            "Leading? Enjoy it. I ate french toast for breakfast and I’m STILL coming.",
            "Just go harder. Stop it. Harder, more effort, more intensity, go freaking harder.",
            "You’re up {lead}. THAT’S NOT A LEAD. THAT’S A SNACK.",
        ]
        case .closeMorning: [
            "The next day, what do you do? You go harder than last time.",
            "It’s close. CLOSE IS GARBAGE. Win or go home.",
            "Normally I do 20. I'm going all out, so hard, crazy hard.",
            "Within {lead}. I’m going HARDER THAN LAST TIME. Are you?",
            "Close fight. Let me review your lunch. Two out of ten.",
            "So I feel rejuvenated, I'm ready to kick some butt at the gym again.",
            "Dead even. I don’t do even. I do HARDER.",
        ]
        case .behindMorning: [
            "Shut up, train harder than last time.",
            "Down {lead}! That effort belongs in the GARBAGE.",
            "You call that training hard? When I go to the gym on a deload day, most of the time I train harder than people who are training hard.",
            "Behind by {lead}. Did you eat french toast all day? Because I did, and I’m STILL ahead.",
            "{lead} behind. HARDER. THAN. LAST. TIME.",
            "You’re losing to a man who never takes a rest day. Think about that.",
            "Down {lead}. I’ve seen more effort from a ketchup packet.",
        ]
        case .bonusWon: [
            "You hit it. FINE. Do it again. HARDER.",
            "Bonus earned. Don’t celebrate. Celebrating is resting.",
            "+{bonus}. GOOD. Now go HARDER THAN LAST TIME.",
            "You did it. Seven out of ten. Like a decent french toast.",
            "Bonus! Okay! OKAY! I’m still not impressed!",
            "Target hit. That’s not garbage. That’s… food. Edible food.",
        ]
        case .bonusMissed: [
            "MISSED IT! GARBAGE effort that belongs in the GARBAGE.",
            "No bonus. Did you eat a donut instead? Two out of ten.",
            "You missed {target}. I never miss. I NEVER REST.",
            "That is the loser talk right there.",
            "No bonus. HARDER THAN LAST TIME means HARDER.",
            "Missed it. I’m reviewing your effort. One star.",
        ]
        case .youTookLead: [
            "You're only doing it for the money? How dare you, how dare you!",
            "YOU TOOK THE LEAD?? I’m going to the gym. RIGHT NOW.",
            "Lead change! I’m not mad! THIS IS JUST HOW I TALK!",
            "You passed me. I’m eating french toast about it.",
            "Ahead of me?! That’s GARBAGE. Wait. That’s you. Okay. Respect.",
            "You lead. I don’t rest. Let’s see who blinks.",
        ]
        case .bossTookLead: [
            "I’M IN FRONT! HARDER THAN LAST TIME!",
            "The lead’s mine. Effort. Look it up.",
            "Up {lead}. That’s what never taking a rest day looks like.",
            "Back on top. Your effort? GARBAGE.",
            "Oh my god, just train hard, and when it's freaking... you're done, you're done. Go home.",
            "I took the lead and I didn’t even skip breakfast.",
        ]
        case .ringClosed: [
            "{ring} closed. Okay. Now close it HARDER.",
            "You closed {ring}. Do it again tomorrow. HARDER.",
            "{ring} ring! Fine! I closed mine at 6 a.m.!",
            "Closed {ring}. That’s not garbage. Rare.",
            "{ring} done. Celebrate with french toast. Then train.",
            "{ring} closed. I’m still yelling. That’s just how I talk.",
        ]
        case .restDay: [
            "YOU TOOK A DAY OFF??",
            "A rest day? I’ve heard of those. Never tried one.",
            "Yesterday was GARBAGE. Today, HARDER THAN LAST TIME.",
            "Rest is for people who lose. Are you people who lose?",
            "You rested. I trained. Guess who’s happy.",
        ]
        case .lastDay: [
            "LAST DAY! You need {need}! HARDER THAN LAST TIME!",
            "Day 7. {need} points. NO EXCUSES. NO GARBAGE.",
            "Final day. You need {need}. I need nothing. I’m the champ.",
            "Last day. {need} to take my belt. You won’t.",
            "Day 7. {need}. Go harder than any time ever.",
        ]
        case .win: [
            "And it is not fair. This is ridiculous.",
            "FINE. TAKE IT. I’M GOING TO THE GYM.",
            "You beat me. I’m eating a whole plate of french toast about this.",
            "Okay. You trained harder than last time. Respect.",
        ]
        case .loss: [
            "Come back when you work HARDER.",
            "I win! That effort belonged in the GARBAGE!",
            "Still champ. Never rested. Never will.",
            "Better luck next time. Next time, go HARDER.",
        ]
        case .rematch: [
            "REMATCH! Harder than last time. Both of us.",
            "You’re back? Good. I never left.",
            "Round two. I didn’t rest. Did you?",
        ]
        case .restDays: [
            "THE NO. 1 CONTENDER? I reviewed your diet. GARBAGE.",
            "Next week you fight ME. Go harder than last time.",
            "I’ve never taken a rest day. You’re taking four? INTERESTING.",
            "No. 1 contender. Sounds fancy. Eat some french toast and come lose.",
            "I’M NOT EVEN WARM YET and you’re resting?",
            "Jeff was a study. I’m the final exam. HARDER THAN LAST TIME.",
        ]
        case .title: []
        }
    }

    private static func dana(_ trigger: CampaignTrigger) -> [String] {
        switch trigger {
        case .restDays: [
            "Nice win. {beaten} is done. {next} is next.",
            "You’re {rank} now. People are talking.",
            "Rest up, {name}. {next} won’t.",
            "I sold out the arena for {next}. Don’t make me look bad.",
            "Four days off. Use them. Then go win.",
            "{record}. That record sells tickets.",
            "Everybody wants to see you and {next}. So do I.",
            "Take the rest. Champions rest. Most of them.",
            "The posters are printed. Your name’s on them.",
            "The phones haven’t stopped. They want {next} versus {name}.",
            "{beaten} wants a rematch. I told him to get in line.",
            "Big fight coming. I don’t say that about everybody.",
            "You looked good out there. Look better next week.",
            "Light days are fine. Zero days are not.",
            "Your average is {baseline} a day. Keep it there and we’re fine.",
            "Rest days don’t count for points. Your body counts them.",
            "{next} has been talking about you all week. Let him.",
            "I don’t pick winners. I pick fights that sell. This one sells.",
            "The whole HFC is watching. So am I.",
            "Recover. Then come back and make this interesting.",
            "You’re ahead of schedule, {name}. I like that.",
            "Media day is tomorrow. Say something loud.",
            "{next} is good. You’re hungrier.",
            "One more win and I start making calls.",
            "Take a breath. Big week coming.",
            "Nobody expected {record}. I did. Mostly.",
            "The odds have you as the underdog. People love an underdog.",
            "I want you fresh for fight week. Rest days are part of the deal.",
            "Want to skip the rest? Say the word. I’ll book it now.",
            "Fight week starts in a few days. Look sharp.",
            "Tickets are moving. Don’t embarrass me.",
            "You earned the rest. Don’t waste it.",
            "{beaten} is still talking. Ignore him.",
            "Everybody counted you out. Keep proving them wrong.",
            "Keep moving on rest days. Little bits add up.",
            "I don’t do pep talks. Win next week.",
        ]
        case .win: [
            "That’s what I’m talking about.",
            "Big win. I can sell that.",
            "You did it, {name}. Now we keep going.",
            "Clean win. The phones are already ringing.",
            "{record}. That’s a record people pay to see.",
            "Great fight. Rest up. The next one’s bigger.",
            "That’s a win. I told everybody you could do it.",
            "Nobody saw that coming. I did.",
            "You’re {rank} now. Act like it.",
        ]
        case .loss: [
            "Shake it off. The rematch starts tomorrow.",
            "Tough week. It happens to everybody.",
            "You lost a fight, not the run. Rematch tomorrow.",
            "Close one. Same opponent, one more week.",
            "Losses sell rematches. I’m booking it.",
            "Get your head right. Fight week starts tomorrow. Again.",
            "That one hurt. Use it.",
            "Nobody remembers the loss if you win the rematch.",
        ]
        case .title: [
            "And new. I told you I could sell that.",
            "HFC champion. Your name, my belt. Wear it well.",
            "From unranked to champion. That’s a story.",
            "{record}. Nobody had you winning this. Except me.",
            "Champion. The phones won’t stop now.",
            "You did it, {name}. Enjoy it. You earned it.",
            "New champion. I’m printing the posters tonight.",
        ]
        default: []
        }
    }

    private static func mikeReplies(_ trigger: CampaignTrigger) -> [CampaignReply] {
        switch trigger {
        case .bonusWon: [
            CampaignReply("Acceptable?", "From me, that’s a standing ovation."),
            CampaignReply("Easy.", "Easy means the target was smart. I set it."),
            CampaignReply("Thanks, professor.", "Don’t thank me. Cite me."),
        ]
        case .bonusMissed: [
            CampaignReply("It depends.", "Don’t use my line. You’re using it wrong."),
            CampaignReply("Tomorrow.", "Tomorrow is a hypothesis. Prove it."),
            CampaignReply("Too much volume.", "There was no volume. That’s the problem."),
        ]
        case .youTookLead: [
            CampaignReply("Science.", "Bad science. I’m reviewing it."),
            CampaignReply("Sorry, Mike.", "Don’t be sorry. Be recoverable."),
            CampaignReply("Catch me.", "I will. Smartly."),
        ]
        case .bossTookLead: [
            CampaignReply("Not for long.", "It depends. Mostly on that being true."),
            CampaignReply("How?", "Thinking. Try it sometime."),
            CampaignReply("Lucky.", "Luck is data you don’t understand."),
        ]
        case .ringClosed: [
            CampaignReply("Thanks.", "That wasn’t a compliment. It was a data point."),
            CampaignReply("More coming.", "Careful. Fatigue is real."),
        ]
        case .restDay: [
            CampaignReply("I needed it.", "Did you? It depends. You didn’t."),
            CampaignReply("Back today.", "Good. Moderate volume. Smart volume."),
        ]
        case .win: [
            CampaignReply("Good fight.", "It was. For you."),
            CampaignReply("Enjoy that lunch.", "Already ordering it."),
        ]
        case .loss: [
            CampaignReply("Next week.", "Next week I’ll be even smarter. Somehow."),
            CampaignReply("Rematch.", "Fine. Bring a bigger brain."),
        ]
        case .rematch: [
            CampaignReply("I’m ready.", "We’ll see. It depends."),
            CampaignReply("Lesson learned.", "Good. Now apply it."),
        ]
        default: []
        }
    }

    private static func jeffReplies(_ trigger: CampaignTrigger) -> [CampaignReply] {
        switch trigger {
        case .bonusWon: [
            CampaignReply("Replicate it.", "I will. With your data. Tomorrow."),
            CampaignReply("Told you.", "Anecdotes aren’t evidence. But noted."),
            CampaignReply("Poll chat.", "Already did. Most say lucky."),
        ]
        case .bonusMissed: [
            CampaignReply("Small sample.", "Correct. But it’s your sample."),
            CampaignReply("Tomorrow.", "I’ll log the prediction."),
            CampaignReply("Bad data.", "The data is fine. Effort is the variable."),
        ]
        case .youTookLead: [
            CampaignReply("Peer review that.", "Submitting it now. Expect revisions."),
            CampaignReply("Outlier?", "I hope so. For my sake."),
            CampaignReply("Read it and weep.", "I read everything. I don’t weep."),
        ]
        case .bossTookLead: [
            CampaignReply("Show me the study.", "It’s the one where I’m winning."),
            CampaignReply("Not for long.", "That’s a hypothesis. Test it."),
            CampaignReply("The poll was rigged.", "The poll was anonymous. And correct."),
        ]
        case .ringClosed: [
            CampaignReply("Logged it?", "In three spreadsheets."),
            CampaignReply("More data.", "That’s my line. But yes."),
        ]
        case .restDay: [
            CampaignReply("Rest is evidence-based.", "Moderately. Today, move."),
            CampaignReply("Back at it.", "Good. Let’s collect better data."),
        ]
        case .win: [
            CampaignReply("Good fight.", "It was. The data agrees."),
            CampaignReply("Correction needed.", "Already drafting it."),
        ]
        case .loss: [
            CampaignReply("Next week.", "I’ll be ready. I’ve read the studies."),
            CampaignReply("Rematch.", "Good. A bigger sample."),
        ]
        case .rematch: [
            CampaignReply("Let’s replicate.", "Let’s. I expect the same result."),
            CampaignReply("New data.", "Exactly what I wanted."),
        ]
        case .restDays: [
            CampaignReply("Read this.", "Already did. Twice."),
            CampaignReply("Bring your studies.", "I always do."),
            CampaignReply("See you at the face-off.", "I’ve prepared slides."),
        ]
        default: []
        }
    }

    private static func gregReplies(_ trigger: CampaignTrigger) -> [CampaignReply] {
        switch trigger {
        case .bonusWon: [
            CampaignReply("Harder than last time.", "THAT’S RIGHT! AGAIN TOMORROW!"),
            CampaignReply("Easy.", "EASY?! Then do MORE!"),
            CampaignReply("Thanks, coach.", "Don’t thank me! Train!"),
        ]
        case .bonusMissed: [
            CampaignReply("I’ll go harder.", "PROVE IT. TOMORROW."),
            CampaignReply("Rough day.", "Rough days make champions! Or GARBAGE."),
            CampaignReply("Sorry.", "Sorry doesn’t burn calories!"),
        ]
        case .youTookLead: [
            CampaignReply("Harder than last time.", "THAT’S MY LINE! I LOVE IT! I HATE IT!"),
            CampaignReply("Calm down.", "I AM CALM. THIS IS CALM."),
            CampaignReply("Catch me.", "I’m already running. I never stopped."),
        ]
        case .bossTookLead: [
            CampaignReply("Not for long.", "TALK IS GARBAGE. SHOW ME."),
            CampaignReply("How?", "No rest days. Ever. That’s how."),
            CampaignReply("Lunch review?", "Grilled chicken. Seven out of ten. Back to work."),
        ]
        case .ringClosed: [
            CampaignReply("Thanks, coach.", "DON’T THANK ME. CLOSE ANOTHER ONE."),
            CampaignReply("Harder?", "ALWAYS HARDER."),
        ]
        case .restDay: [
            CampaignReply("I needed rest.", "NEEDED?? Nobody NEEDS rest!"),
            CampaignReply("Back today.", "GOOD. HARDER THAN LAST TIME."),
        ]
        case .win: [
            CampaignReply("Good fight, champ.", "Former champ. Don’t rub it in."),
            CampaignReply("French toast on me.", "Extra syrup. I earned it. Sort of."),
        ]
        case .loss: [
            CampaignReply("I’ll be back.", "GOOD! Come back HARDER!"),
            CampaignReply("Rematch.", "Anytime. I never rest."),
        ]
        case .rematch: [
            CampaignReply("Harder than last time.", "THAT’S THE SPIRIT!"),
            CampaignReply("Let’s go.", "LET’S GO!"),
        ]
        case .restDays: [
            CampaignReply("See you at the face-off.", "I’LL BE THERE EARLY. I’M ALWAYS EARLY."),
            CampaignReply("My diet’s fine.", "I’ll be the judge of that. One star."),
            CampaignReply("Rest is smart.", "Rest is GARBAGE."),
        ]
        default: []
        }
    }

    private static func danaReplies(_ trigger: CampaignTrigger) -> [CampaignReply] {
        switch trigger {
        case .restDays: [
            CampaignReply("Book it.", "Already did."),
            CampaignReply("I need the rest.", "Take it. Then go to work."),
            CampaignReply("Can I skip the rest?", "Say the word in the ••• menu. I’ll make the call."),
        ]
        case .win: [
            CampaignReply("Thanks, Dana.", "Don’t thank me. Keep winning."),
            CampaignReply("What’s next?", "A bigger fight. A bigger crowd."),
        ]
        case .loss: [
            CampaignReply("I’ll get him.", "Good. That’s what I want to hear."),
            CampaignReply("Tough week.", "Tough weeks sell rematches."),
        ]
        case .title: [
            CampaignReply("Thanks, Dana.", "You earned it. I just sold it."),
            CampaignReply("Defend it?", "We’ll talk. Enjoy tonight."),
        ]
        default: []
        }
    }
}
