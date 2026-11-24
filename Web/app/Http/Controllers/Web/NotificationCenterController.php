<?php

namespace App\Http\Controllers\Web;

use App\Http\Controllers\Controller;
use App\Services\NotificationService;
use Illuminate\Contracts\View\View;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

class NotificationCenterController extends Controller
{
    public function index(Request $request): View
    {
        $query = $request->user()->notifications()->latest();
        $selected = $request->query('notification');
        if (is_string($selected)) {
            $query->reorder()->orderByRaw('case when id = ? then 0 else 1 end', [$selected])->latest();
        }
        if ($request->boolean('unread')) {
            $query->whereNull('read_at');
        }

        return view('notifications.index', ['notifications' => $query->paginate(20)->withQueryString()]);
    }

    public function feed(Request $request): JsonResponse
    {
        $selected = $request->validate(['notification' => ['nullable', 'uuid']])['notification'] ?? null;
        $notifications = $request->user()->notifications()->latest();
        if ($selected !== null) {
            $notifications->reorder()->orderByRaw('case when id = ? then 0 else 1 end', [$selected])->latest();
        }

        return response()->json([
            'unread_count' => $request->user()->unreadNotifications()->count(),
            'notifications' => $notifications->limit(10)->get()->map(fn ($notification) => [
                'id' => $notification->id,
                'title' => $notification->data['title'] ?? 'Notification',
                'message' => $notification->data['message'] ?? '',
                'read_at' => $notification->read_at,
                'created_at' => $notification->created_at,
                'reminder_sent_at' => $notification->reminder_sent_at
                    ? Carbon::parse($notification->reminder_sent_at)->utc()->toIso8601String()
                    : null,
            ]),
        ]);
    }

    public function read(Request $request, string $id): RedirectResponse
    {
        $request->user()->notifications()->findOrFail($id)->markAsRead();

        return back()->with('success', 'Notification marked as read.');
    }

    public function readAll(Request $request): RedirectResponse
    {
        $request->user()->unreadNotifications()->update(['read_at' => now()]);

        return back()->with('success', 'All notifications marked as read.');
    }

    public function seen(Request $request): JsonResponse
    {
        $data = $request->validate(['notification_id' => ['nullable', 'uuid']]);
        NotificationService::acknowledge($request->user(), $data['notification_id'] ?? null);

        return response()->json(['ok' => true]);
    }

    public function storePushToken(Request $request): JsonResponse
    {
        $data = $request->validate(['token' => ['required', 'string', 'max:1024']]);
        DB::table('web_push_tokens')->upsert([
            ['token_hash' => hash('sha256', $data['token']), 'token' => $data['token'], 'user_id' => $request->user()->id],
        ], ['token_hash'], ['token', 'user_id']);

        return response()->json(['ok' => true]);
    }

    public function deletePushToken(Request $request): JsonResponse
    {
        $data = $request->validate(['token' => ['required', 'string', 'max:1024']]);
        DB::table('web_push_tokens')->where('user_id', $request->user()->id)
            ->where('token_hash', hash('sha256', $data['token']))->delete();

        return response()->json(['ok' => true]);
    }
}
