'use strict';
// Shared by request feedback and snapshot-driven background feedback.
(function(root){
 const labels={telegram_select_ipa:'Mac đang đọc IPA để gửi Telegram…',telegram_resolve_recipient:'Đang kiểm tra người nhận Telegram…',telegram_send_ipa:'Mac đang gửi IPA lên Telegram…',prepare_delivery_batch:'Mac đang duyệt đủ 5 IPA…',verify_delivery_batch:'Mac đang Verify lô IPA…',deliver_delivery_batch:'Mac đang gửi tuần tự các IPA đã xác nhận…',select_delivery_review:'Đang mở kết quả Build…',check_upload_status:"Đang đối chiếu trạng thái Apple…",apple_connection_save:'Đang lưu kết nối Apple vào Keychain…',settings_save:'Đang kiểm tra và lưu kết nối…',settings_verify:'Đang kiểm tra backend…',background_login:'Đang đổi chế độ tự khởi động…',telegram_connect:'Đang lưu kết nối Telegram trên Mac…',telegram_reconnect:'Đang kết nối Telegram…',telegram_auth:'Đang xác nhận với Telegram…',telegram_disconnect:'Đang đóng kết nối Telegram…',cleanup_auto:'Đang dọn IPA cũ và xóa tiến độ…',transporter_setup:'Đang chờ bạn chọn Transporter trên Mac…',transporter_probe:'Đang kiểm tra Transporter CLI…',transporter_cancel_setup:'Đang đóng bộ chọn…',verify_review:'Apple altool đang xác minh IPA…',deliver_review:'Đang đối chiếu và gửi bằng Transporter…',new:'Đang tạo tác vụ…',edit:'Đang mở game để Update…',select_input:'Mac đang đọc thông tin IPA…',select_profile:'Mac đang đọc profile…',sign:'Mac đang ký và kiểm tra IPA…',save_name:'Đang lưu tên history…',rename:'Đang lưu tên history…',review_ipa:'Mac đang kiểm tra bản IPA đã ký…',handoff_review:'Đang chuyển IPA sang Transporter…',lock:'Đang khóa game…',unlock:'Đang mở khóa game…',delete:'Đang khóa và xóa game khỏi history…',sync:'Đang đồng bộ history…',refresh:'Mac đang đọc chứng chỉ và profile…',telegram_saved:'Mac đang lấy danh sách IPA từ Telegram…',telegram_link:'Mac đang kiểm tra liên kết Telegram…',telegram_download:'Mac đang chuẩn bị tải IPA…',telegram_resume:'Mac đang tiếp tục tải IPA…',telegram_pause:'Mac đang tạm dừng tải…',telegram_use:'Mac đang đọc IPA đã tải để ký…'};
 function key(action,values={}){return action+':'+(values.gameID||values.id||values.path||values.reviewID||'')+(values.artifactID?':'+values.artifactID:'');}
 function waiting(op,data){
  if(!op||!data)return false;
  switch(op.action){
   case 'select_input':case 'telegram_use':return !!data.readingIPA;
   case 'select_profile':return !!data.readingProfile;
   case 'refresh':return !!data.refreshingIdentities||!!data.refreshingProfiles;
   case 'telegram_select_ipa':return !!data.telegram?.preparingExport;
   case 'telegram_send_ipa':return !!data.telegram?.uploading;
   case 'telegram_resolve_recipient':case 'telegram_connect':case 'telegram_auth':case 'telegram_saved':return !!data.telegram?.working;
   case 'telegram_link':case 'telegram_download':case 'telegram_resume':return !!data.telegram?.working||!!data.telegram?.downloading;
   case 'transporter_setup':return ['selecting','connecting'].includes(data.transporter?.automation?.capturePhase);
   case 'prepare_delivery_batch':case 'verify_delivery_batch':case 'deliver_delivery_batch':case 'check_upload_status':case 'settings_save':case 'cleanup_auto':case 'transporter_probe':case 'sign':case 'review_ipa':case 'handoff_review':case 'verify_review':case 'deliver_review':case 'sync':case 'lock':case 'unlock':case 'delete':return !!data.busy;
   default:return false;
  }
 }
 function label(action,data){
  if(['telegram_link','telegram_download','telegram_resume'].includes(action)&&data?.telegram?.downloading)return 'Mac đang tải và lưu IPA từ Telegram…';
  return labels[action]||'Đang xử lý trên Mac…';
 }
 function message(data){
  if(!data)return 'Đang kết nối và tải dữ liệu từ Mac…';
  if(data.busy)return data.status||'Mac đang xử lý IPA…';
  if(data.restoringDraft)return 'Mac đang khôi phục bản nháp ký…';
  if(data.readingIPA)return 'Mac đang đọc Version, Build và thông tin IPA…';
  if(data.readingProfile)return 'Mac đang đọc Bundle ID từ profile…';
  if(data.refreshingIdentities||data.refreshingProfiles)return 'Mac đang tải lại chứng chỉ và profile…';
  if(data.checkingBackend)return 'Mac đang kiểm tra kết nối backend…';
  if(data.loadingCredentials)return data.credentialStatus||'Đang chờ xác nhận Keychain trên Mac…';
  if(data.telegram?.working)return 'Mac đang xử lý yêu cầu Telegram…';
  if(data.telegram?.downloading)return 'Mac đang tải và lưu IPA từ Telegram…';
  return '';
 }
 function freshPoll(epoch,currentEpoch,startedSending,sending){return epoch===currentEpoch&&!startedSending&&!sending;}
 function compatibility(pageRevision,pageVersion,data,dirty,sending){
  const mismatch=Number(data?.uiRevision)!==Number(pageRevision)||(!!pageVersion&&data?.version!==pageVersion);
  return {mismatch,reload:mismatch&&!dirty&&!sending&&!data?.busy&&!data?.readingIPA&&!data?.readingProfile};
 }
 const api=Object.freeze({key,waiting,label,message,freshPoll,compatibility});
 root.GameAccessLoading=api;
 if(typeof module!=='undefined'&&module.exports)module.exports=api;
})(globalThis);
